import SwiftUI

/// 오늘 남은 일정과 일정별 출발 시각
struct TodayView: View {
    @EnvironmentObject private var calendar: CalendarService
    @EnvironmentObject private var location: LocationManager
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.bufferMinutes) private var bufferMinutes = 5
    @AppStorage(SettingsKey.departureAlerts) private var departureAlerts = false

    let onShowRoute: (Place) -> Void

    var body: some View {
        NavigationStack {
            Group {
                switch calendar.status {
                case .fullAccess:
                    eventList
                case .notDetermined:
                    MessageState(
                        icon: "calendar.badge.plus",
                        title: "캘린더를 연결해 주세요",
                        detail: "오늘 일정의 장소까지 이동 시간을 계산해 출발 시각을 알려 드려요. 일정은 기기 안에서만 읽어요.",
                        actionTitle: "캘린더 접근 허용"
                    ) {
                        Task {
                            await calendar.requestAccess()
                            await refresh()
                        }
                    }
                default:
                    MessageState(
                        icon: "calendar.badge.exclamationmark",
                        title: "캘린더 전체 접근 권한이 필요해요",
                        detail: "설정 앱에서 오늘맵의 캘린더 접근을 '전체 접근'으로 바꿔 주세요.",
                        actionTitle: "설정 열기"
                    ) {
                        openSystemSettings()
                    }
                }
            }
            .navigationTitle("오늘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if calendar.hasAccess {
                        Button {
                            Task { await refresh() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel("새로 고침")
                        .disabled(calendar.state == .loading)
                    }
                }
            }
            .task { await refresh() }
        }
    }

    @ViewBuilder
    private var eventList: some View {
        if calendar.state == .loading && calendar.events.isEmpty {
            ProgressView("일정을 읽는 중이에요")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if calendar.events.isEmpty {
            MessageState(icon: "calendar", title: "오늘 남은 일정이 없어요", detail: "종일 일정은 출발 시각 계산에서 빼요.")
        } else {
            List {
                if location.location == nil {
                    Label("현재 위치를 알 수 없어 이동 시간을 계산하지 못했어요.", systemImage: "location.slash")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(calendar.events) { event in
                    EventRow(event: event) {
                        if let place = event.place {
                            onShowRoute(place)
                            dismiss()
                        }
                    }
                }
                Section {
                    Text("출발 시각은 일정 시작에서 이동 시간과 여유 \(bufferMinutes)분을 뺀 값이에요. 이동 시간은 새로 고친 시점의 Apple 지도 예상치라 실제 교통 상황과 다를 수 있어요.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .listStyle(.plain)
            .refreshable { await refresh() }
        }
    }

    private func refresh() async {
        await calendar.refresh(origin: location.location, bufferMinutes: bufferMinutes)
        if departureAlerts {
            await DepartureNotifier.reschedule(for: calendar.events)
        }
    }
}

private struct EventRow: View {
    let event: DayEvent
    let onShowRoute: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.clock(event.start))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(event.title)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
            }
            if let locationText = event.locationText {
                Label(locationText.components(separatedBy: .newlines).first ?? locationText, systemImage: "mappin")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            } else {
                Text("장소가 없는 일정")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }

            if let leaveAt = event.leaveAt, let travelTime = event.travelTime, let mode = event.travelMode {
                HStack(spacing: Theme.Space.s) {
                    badge(leaveAt: leaveAt)
                    Text("\(mode.label) 약 \(Format.duration(travelTime))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                }
                SourceStamp(source: AppleRouteProvider.sourceName, date: event.computedAt, verb: "계산")
                Button("경로 보기", action: onShowRoute)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            } else if let problem = event.problem {
                StatusBadge(text: problem, kind: .neutral)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }

    @ViewBuilder
    private func badge(leaveAt: Date) -> some View {
        switch event.urgency {
        case .late:
            StatusBadge(text: "\(Format.clock(leaveAt)) 출발 시각 지남", kind: .warning)
        case .soon:
            StatusBadge(text: "\(Format.clock(leaveAt)) 곧 출발", kind: .caution)
        default:
            StatusBadge(text: "\(Format.clock(leaveAt)) 출발", kind: .good)
        }
    }
}
