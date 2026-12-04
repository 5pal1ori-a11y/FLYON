import Foundation
import MapKit

/// 경로 공급자. 지도·경로 서비스를 바꿀 때 이 프로토콜의 구현만 추가한다.
protocol RouteProvider {
    /// origin이 nil이면 현재 위치에서 출발한다.
    func routes(from origin: Place?, to destination: Place, mode: TravelMode) async throws -> [RouteOption]
}

struct RouteFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Apple MapKit 경로. 도보·자동차는 상세 경로, 대중교통은 예상 소요 시간만 받는다.
struct AppleRouteProvider: RouteProvider {
    static let sourceName = "Apple 지도"

    func routes(from origin: Place?, to destination: Place, mode: TravelMode) async throws -> [RouteOption] {
        let request = MKDirections.Request()
        request.source = origin?.mapItem ?? MKMapItem.forCurrentLocation()
        request.destination = destination.mapItem
        request.transportType = mode.transportType
        request.requestsAlternateRoutes = mode != .transit

        let directions = MKDirections(request: request)
        do {
            if mode == .transit {
                let eta = try await directions.calculateETA()
                return [RouteOption(
                    mode: mode,
                    travelTime: eta.expectedTravelTime,
                    distance: eta.distance > 0 ? eta.distance : nil,
                    arrival: eta.expectedArrivalDate,
                    polyline: nil,
                    steps: [],
                    name: "대중교통 예상",
                    notices: [],
                    estimateOnly: true,
                    source: Self.sourceName,
                    fetchedAt: Date()
                )]
            }
            let response = try await directions.calculate()
            let now = Date()
            return response.routes.map { route in
                RouteOption(
                    mode: mode,
                    travelTime: route.expectedTravelTime,
                    distance: route.distance,
                    arrival: now.addingTimeInterval(route.expectedTravelTime),
                    polyline: route.polyline,
                    steps: route.steps.map(\.instructions).filter { !$0.isEmpty },
                    name: route.name,
                    notices: route.advisoryNotices,
                    estimateOnly: false,
                    source: Self.sourceName,
                    fetchedAt: now
                )
            }
        } catch {
            throw RouteFailure(message: Self.describe(error, mode: mode))
        }
    }

    static func describe(_ error: Error, mode: TravelMode) -> String {
        if let mkError = error as? MKError {
            switch mkError.code {
            case .directionsNotFound:
                return mode == .transit
                    ? "이 구간의 대중교통 예상 시간을 Apple 지도에서 받지 못했어요."
                    : "이 구간의 \(mode.label) 경로를 찾지 못했어요."
            case .loadingThrottled:
                return "요청이 잠시 많았어요. 조금 뒤에 다시 시도해 주세요."
            case .serverFailure:
                return "지도 서버에서 응답을 받지 못했어요. 네트워크 연결을 확인해 주세요."
            default:
                break
            }
        }
        if (error as? URLError) != nil {
            return "네트워크에 연결되어 있지 않아요."
        }
        return "경로를 불러오지 못했어요. 위치 권한과 네트워크 연결을 확인해 주세요."
    }
}

enum PlaceSearch {
    /// 검색어에 가장 가까운 장소 하나를 찾는다.
    static func first(query: String, near region: MKCoordinateRegion?) async -> Place? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region { request.region = region }
        guard let response = try? await MKLocalSearch(request: request).start(),
              let item = response.mapItems.first else { return nil }
        return Place(mapItem: item)
    }

    static func resolve(_ completion: MKLocalSearchCompletion) async -> Place? {
        let request = MKLocalSearch.Request(completion: completion)
        guard let response = try? await MKLocalSearch(request: request).start(),
              let item = response.mapItems.first else { return nil }
        return Place(mapItem: item)
    }
}

/// 입력 중 자동 완성
final class SearchCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    @Published var failed = false

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
    }

    func update(query: String, region: MKCoordinateRegion?) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if let region { completer.region = region }
        if trimmed.isEmpty {
            results = []
            failed = false
            completer.cancel()
        } else {
            completer.queryFragment = trimmed
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results
        failed = false
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
        failed = true
    }
}
