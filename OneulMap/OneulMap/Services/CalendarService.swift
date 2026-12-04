import CoreLocation
import EventKit
import Foundation
import MapKit

/// 오늘 일정 하나와 그 장소까지의 출발 계획
struct DayEvent: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let locationText: String?
    let place: Place?
    /// 이동 시간을 받은 경우에만 값이 있다.
    let travelTime: TimeInterval?
    let travelMode: TravelMode?
    let leaveAt: Date?
    /// 이동 시간을 계산하지 못한 이유
    let problem: String?
    let computedAt: Date

    enum Urgency { case relaxed, soon, late }

    var urgency: Urgency? {
        guard let leaveAt else { return nil }
        let remaining = leaveAt.timeIntervalSinceNow
        if remaining < 0 { return .late }
        if remaining < 15 * 60 { return .soon }
        return .relaxed
    }
}

/// Apple 캘린더(EventKit)에서 오늘 남은 일정을 읽고 출발 시각을 계산한다.
/// 일정은 기기 안에서만 읽고 서버로 보내지 않는다.
@MainActor
final class CalendarService: ObservableObject {
    @Published var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    @Published var events: [DayEvent] = []
    @Published var state: LoadState = .idle

    private let store = EKEventStore()
    /// 지도 서버 요청을 아끼기 위해 이동 시간은 앞선 일정 몇 개만 계산한다.
    private let travelLookupLimit = 5

    var hasAccess: Bool { status == .fullAccess }

    var nextDeparture: DayEvent? {
        events.first { $0.leaveAt != nil && $0.start > Date() }
    }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        status = EKEventStore.authorizationStatus(for: .event)
    }

    func refresh(origin: CLLocation?, bufferMinutes: Int) async {
        status = EKEventStore.authorizationStatus(for: .event)
        guard hasAccess else {
            events = []
            state = .idle
            return
        }
        state = .loading

        let now = Date()
        let calendar = Calendar.current
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        let predicate = store.predicateForEvents(withStart: now, end: endOfDay, calendars: nil)
        let raw = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }

        var result: [DayEvent] = []
        var lookups = 0
        for event in raw {
            let text = event.location?.trimmingCharacters(in: .whitespacesAndNewlines)
            let locationText = (text?.isEmpty ?? true) ? nil : text
            var place: Place?
            var travelTime: TimeInterval?
            var mode: TravelMode?
            var problem: String?

            if let locationText {
                if lookups >= travelLookupLimit {
                    problem = "이동 시간은 앞선 일정 \(travelLookupLimit)개까지만 계산해요."
                } else if let origin {
                    lookups += 1
                    place = await resolvePlace(event: event, text: locationText, near: origin)
                    if let place {
                        if let estimate = await estimate(from: origin, to: place) {
                            travelTime = estimate.time
                            mode = estimate.mode
                        } else {
                            problem = "이동 시간을 받지 못했어요."
                        }
                    } else {
                        problem = "일정에 적힌 장소를 지도에서 찾지 못했어요."
                    }
                } else {
                    problem = "현재 위치를 알 수 없어 이동 시간을 계산하지 못했어요."
                }
            }

            let rawTitle: String = event.title ?? ""
            let leaveAt = travelTime.map {
                event.startDate.addingTimeInterval(-$0 - Double(bufferMinutes) * 60)
            }
            result.append(DayEvent(
                id: event.eventIdentifier ?? UUID().uuidString,
                title: rawTitle.isEmpty ? "제목 없는 일정" : rawTitle,
                start: event.startDate,
                end: event.endDate,
                locationText: locationText,
                place: place,
                travelTime: travelTime,
                travelMode: mode,
                leaveAt: leaveAt,
                problem: problem,
                computedAt: now
            ))
        }
        events = result
        state = .loaded
    }

    private func resolvePlace(event: EKEvent, text: String, near origin: CLLocation) async -> Place? {
        if let geo = event.structuredLocation?.geoLocation {
            let firstLine = text.components(separatedBy: .newlines).first ?? text
            return Place(name: firstLine, address: "", coordinate: geo.coordinate)
        }
        let region = MKCoordinateRegion(center: origin.coordinate, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        return await PlaceSearch.first(query: text, near: region)
    }

    /// 대중교통 예상 시간을 먼저 받고, 없으면 자동차 기준으로 받는다.
    private func estimate(from origin: CLLocation, to place: Place) async -> (time: TimeInterval, mode: TravelMode)? {
        for mode in [TravelMode.transit, .driving] {
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin.coordinate))
            request.destination = place.mapItem
            request.transportType = mode.transportType
            if let eta = try? await MKDirections(request: request).calculateETA() {
                return (eta.expectedTravelTime, mode)
            }
        }
        return nil
    }
}
