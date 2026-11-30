import SwiftUI

@MainActor
@Observable
final class TimetableViewModel {
    private(set) var weekStart: Date
    var selectedDay: Date
    private(set) var state: LoadState<[TimetableEntry]> = .loading
    private(set) var isStale = false
    private(set) var isTruncated = false

    init(now: Date = Date()) {
        let day = Self.defaultDay(now)
        weekStart = SDCalendar.startOfWeek(day)
        selectedDay = day
    }

    /// 주말에는 다음 주 월요일을 기본으로 보여준다.
    private static func defaultDay(_ now: Date) -> Date {
        let today = SDCalendar.startOfDay(now)
        guard SDCalendar.isWeekend(today) else { return today }
        return SDCalendar.addDays(7, to: SDCalendar.startOfWeek(today))
    }

    var days: [Date] { SDCalendar.schoolWeek(startingAt: weekStart) }

    var isDefaultWeek: Bool {
        SDCalendar.isSameDay(weekStart, SDCalendar.startOfWeek(Self.defaultDay(Date())))
    }

    func moveWeek(by offset: Int) {
        let index = max(0, days.firstIndex { SDCalendar.isSameDay($0, selectedDay) } ?? 0)
        weekStart = SDCalendar.addDays(7 * offset, to: weekStart)
        selectedDay = SDCalendar.addDays(index, to: weekStart)
        state = .loading
    }

    func resetToToday() {
        let day = Self.defaultDay(Date())
        let newWeek = SDCalendar.startOfWeek(day)
        if !SDCalendar.isSameDay(newWeek, weekStart) { state = .loading }
        weekStart = newWeek
        selectedDay = day
    }

    func entries(on day: Date) -> [TimetableEntry] {
        let ymd = SDCalendar.ymd(day)
        return (state.value ?? []).filter { $0.date == ymd }
    }

    func load(profile: StudentProfile, repository: SchoolRepository, force: Bool) async {
        let requestedWeek = weekStart
        do {
            let fetched = try await repository.timetable(profile: profile, weekStart: requestedWeek, force: force)
            guard SDCalendar.isSameDay(requestedWeek, weekStart) else { return }
            isStale = fetched.isStale
            isTruncated = fetched.isTruncated
            state = .loaded(fetched.value)
        } catch is CancellationError {
            return
        } catch {
            guard SDCalendar.isSameDay(requestedWeek, weekStart) else { return }
            if state.value == nil { state = .failed(error.localizedDescription) }
        }
    }
}

struct TimetableView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @State private var model = TimetableViewModel()
    @State private var retryCount = 0

    private var reloadKey: String {
        "\(profile.cacheKey)|\(app.refreshToken)|\(SDCalendar.ymd(model.weekStart))|\(retryCount)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.l) {
                    SDPeriodBar(
                        title: SDCalendar.weekTitle(startingAt: model.weekStart),
                        resetTitle: model.isDefaultWeek ? nil : "이번 주",
                        onPrevious: { model.moveWeek(by: -1) },
                        onNext: { model.moveWeek(by: 1) },
                        onReset: { model.resetToToday() }
                    )
                    dayPicker
                    if model.isStale { SDNotice(kind: .stale) }
                    if model.isTruncated { SDNotice(kind: .truncated) }
                    dayCard
                    Text("과목은 학교가 나이스에 등록한 정보예요. 수업 시간은 MY에서 설정한 값으로 계산해요.")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.horizontal, SDSpace.xs)
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.bottom, SDSpace.xxl)
            }
            .background(Color.sdBackground)
            .navigationTitle("시간표")
            .refreshable {
                await model.load(profile: profile, repository: app.repository, force: true)
            }
            .task(id: reloadKey) {
                await model.load(profile: profile, repository: app.repository, force: false)
            }
            .sensoryFeedback(.selection, trigger: model.selectedDay)
        }
    }

    // MARK: 요일 선택

    private var dayPicker: some View {
        HStack(spacing: SDSpace.s) {
            ForEach(model.days, id: \.self) { day in
                let isSelected = SDCalendar.isSameDay(day, model.selectedDay)
                let isToday = SDCalendar.isSameDay(day, Date())
                Button {
                    model.selectedDay = day
                } label: {
                    VStack(spacing: SDSpace.xs) {
                        Text(SDCalendar.string(day, "E"))
                            .font(.sdCaptionStrong)
                        Text(SDCalendar.string(day, "d"))
                            .font(.sdBodyStrong)
                            .monospacedDigit()
                        Circle()
                            .fill(isToday ? (isSelected ? Color.white : Color.sdPrimary) : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.sdText)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(
                        isSelected ? Color.sdPrimary : Color.sdSurface,
                        in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SDCalendar.string(day, "M월 d일 EEEE") + (isToday ? ", 오늘" : ""))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: 선택한 날의 시간표

    private var dayCard: some View {
        SDCard {
            switch model.state {
            case .loading:
                SDLoading()
            case .failed(let message):
                SDStateMessage(
                    systemImage: "exclamationmark.triangle", title: "시간표를 불러오지 못했어요",
                    message: message, retry: { retryCount += 1 }
                )
            case .loaded:
                let entries = model.entries(on: model.selectedDay)
                if entries.isEmpty {
                    SDStateMessage(
                        systemImage: "calendar.badge.exclamationmark",
                        title: "등록된 시간표가 없어요",
                        message: "방학이나 휴업일이거나, 학교에서 아직 등록하지 않았을 수 있어요."
                    )
                } else {
                    TimelineView(.everyMinute) { context in
                        let statuses = PeriodRow.statuses(
                            for: entries, settings: app.periodSettings,
                            isToday: SDCalendar.isSameDay(context.date, model.selectedDay),
                            nowMinutes: SDCalendar.minutesOfDay(context.date)
                        )
                        VStack(spacing: 0) {
                            ForEach(entries) { entry in
                                PeriodRow(
                                    entry: entry,
                                    timeLabel: app.periodSettings.label(for: entry.period),
                                    status: statuses[entry.period] ?? .normal
                                )
                            }
                        }
                        .padding(.horizontal, -SDSpace.m)
                    }
                }
            }
        }
    }
}
