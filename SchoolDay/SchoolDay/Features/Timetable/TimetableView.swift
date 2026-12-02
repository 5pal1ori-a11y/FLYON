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

    var weekEntries: [TimetableEntry] { state.value ?? [] }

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
    @State private var editTarget: PeriodEditTarget?
    @State private var isSharing = false
    @State private var isConfirmingReset = false
    /// false: 하루 목록, true: 일주일 표. 마지막으로 고른 보기를 기억한다. (MY > 시간표 설정과 같은 값)
    @AppStorage("timetable.showsWeek") private var showsWeek = false

    private var reloadKey: String {
        "\(profile.cacheKey)|\(app.refreshToken)|\(SDCalendar.ymd(model.weekStart))|\(retryCount)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.l) {
                    Text("\(profile.school.name) · \(profile.classLabel)")
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.horizontal, SDSpace.xs)
                        .padding(.top, -SDSpace.s)
                    Picker("보기", selection: $showsWeek) {
                        Text("하루").tag(false)
                        Text("일주일").tag(true)
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: SDSpace.s) {
                        SDPeriodBar(
                            title: SDCalendar.weekTitle(startingAt: model.weekStart),
                            resetTitle: model.isDefaultWeek ? nil : "이번 주",
                            onPrevious: { model.moveWeek(by: -1) },
                            onNext: { model.moveWeek(by: 1) },
                            onReset: { model.resetToToday() }
                        )
                        if !showsWeek {
                            SDWeekStrip(days: model.days, selected: model.selectedDay) { model.selectedDay = $0 }
                        }
                    }
                    if model.isStale { SDNotice(kind: .stale) }
                    if model.isTruncated { SDNotice(kind: .truncated) }
                    if showsWeek {
                        weekContent
                    } else {
                        dayContent
                    }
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
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            isSharing = true
                        } label: {
                            Label("시간표 공유", systemImage: "square.and.arrow.up")
                        }
                        Button(role: .destructive) {
                            isConfirmingReset = true
                        } label: {
                            Label("직접 수정한 내용 초기화", systemImage: "arrow.counterclockwise")
                        }
                        .disabled(app.timetableEdits.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("시간표 메뉴")
                }
            }
            .onAppear {
                // 스크린샷 · UI 테스트(디버그 전용)에서는 기억해 둔 보기와 상관없이 정해진 보기로 시작한다.
                if let screen = DebugScreenshot.screen { showsWeek = screen == "timetable-week" }
            }
            .task {
                // 스크린샷 모드(디버그 전용): 데이터를 받은 뒤 수정·공유 화면을 연다.
                guard let screen = DebugScreenshot.screen, screen.hasPrefix("timetable-") else { return }
                try? await Task.sleep(for: .seconds(4))
                if screen == "timetable-edit" {
                    edit(period: 3, schoolSubject: schoolSubject(period: 3))
                } else if screen == "timetable-share" {
                    isSharing = true
                }
            }
            .sheet(item: $editTarget) { target in
                PeriodEditSheet(target: target)
            }
            .sheet(isPresented: $isSharing) {
                TimetableShareSheet(
                    title: "\(profile.school.name) \(profile.classLabel)",
                    days: model.days,
                    columns: model.days.map { app.periods(on: $0, weekEntries: model.weekEntries) },
                    settings: app.periodSettings
                )
            }
            .confirmationDialog(
                "직접 수정한 시간표를 모두 지울까요?", isPresented: $isConfirmingReset, titleVisibility: .visible
            ) {
                Button("초기화", role: .destructive) { app.resetTimetableEdits() }
                Button("취소", role: .cancel) {}
            } message: {
                Text("학교가 나이스에 등록한 시간표로 돌아가요.")
            }
        }
    }

    private func edit(period: Int, schoolSubject: String?) {
        editTarget = PeriodEditTarget(
            weekday: SDCalendar.weekdayIndex(model.selectedDay), period: period, schoolSubject: schoolSubject
        )
    }

    private func schoolSubject(period: Int) -> String? {
        let ymd = SDCalendar.ymd(model.selectedDay)
        return model.weekEntries.first { $0.date == ymd && $0.period == period }?.subject
    }

    // MARK: 선택한 날의 시간표

    @ViewBuilder
    private var dayContent: some View {
        switch model.state {
        case .loading:
            SDCard { SDLoading() }
        case .failed(let message):
            SDCard {
                SDStateMessage(
                    systemImage: "exclamationmark.triangle", title: "시간표를 불러오지 못했어요",
                    message: message, retry: { retryCount += 1 }
                )
            }
        case .loaded:
            let periods = app.periods(on: model.selectedDay, weekEntries: model.weekEntries)
            if periods.isEmpty && model.weekEntries.isEmpty {
                // 학교가 이번 주 시간표를 등록하지 않은 경우: 직접 입력할 수 있게 한다.
                SDCard {
                    SDStateMessage(
                        systemImage: "calendar.badge.exclamationmark",
                        title: "등록된 시간표가 없어요",
                        message: "방학이거나 학교에서 아직 등록하지 않았을 수 있어요.",
                        retryTitle: "직접 입력하기",
                        retry: { edit(period: 1, schoolSubject: nil) }
                    )
                }
            } else if periods.isEmpty {
                SDCard {
                    SDStateMessage(
                        systemImage: "moon.zzz",
                        title: "수업이 없는 날이에요",
                        message: "공휴일이나 휴업일일 수 있어요."
                    )
                }
            } else {
                TimelineView(.everyMinute) { context in
                    let clock = DebugScreenshot.now(context.date)
                    let now = SDCalendar.minutesOfDay(clock)
                    let statuses = PeriodStatus.map(
                        for: periods, settings: app.periodSettings,
                        isToday: SDCalendar.isSameDay(clock, model.selectedDay), nowMinutes: now
                    )
                    VStack(spacing: 0) {
                        if SDCalendar.isSameDay(clock, model.selectedDay) {
                            NowBar(
                                moment: ClassMoment.resolve(periods: periods, settings: app.periodSettings, nowMinutes: now),
                                settings: app.periodSettings
                            )
                            .padding(.bottom, SDSpace.s)
                        }
                        ForEach(periods) { item in
                            Button {
                                edit(period: item.period, schoolSubject: schoolSubject(period: item.period))
                            } label: {
                                PeriodBlockRow(
                                    item: item, settings: app.periodSettings,
                                    status: statuses[item.period] ?? .normal, nowMinutes: now
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("눌러서 수정")

                            if item.period == app.periodSettings.lunchAfterPeriod,
                               periods.contains(where: { $0.period > item.period }) {
                                lunchMarker
                            }
                        }
                    }
                }

                Button {
                    edit(period: (periods.map(\.period).max() ?? 0) + 1, schoolSubject: nil)
                } label: {
                    Label("교시 추가", systemImage: "plus")
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.leading, SDSpace.m)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("과목은 학교가 나이스에 등록한 정보예요. 연필 표시는 직접 수정한 과목이고, 수업 시간은 MY에서 설정한 값으로 계산해요.")
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
                    .padding(.horizontal, SDSpace.xs)
                    .padding(.top, SDSpace.s)
            }
        }
    }

    // MARK: 일주일 표

    @ViewBuilder
    private var weekContent: some View {
        switch model.state {
        case .loading:
            SDCard { SDLoading() }
        case .failed(let message):
            SDCard {
                SDStateMessage(
                    systemImage: "exclamationmark.triangle", title: "시간표를 불러오지 못했어요",
                    message: message, retry: { retryCount += 1 }
                )
            }
        case .loaded:
            let columns = model.days.map { app.periods(on: $0, weekEntries: model.weekEntries) }
            if columns.allSatisfy(\.isEmpty) {
                SDCard {
                    SDStateMessage(
                        systemImage: "calendar.badge.exclamationmark",
                        title: "이번 주에 등록된 시간표가 없어요",
                        message: "'하루' 보기에서 직접 입력할 수 있어요."
                    )
                }
            } else {
                TimelineView(.everyMinute) { context in
                    weekTable(columns: columns, clock: DebugScreenshot.now(context.date))
                }
                Text("칸을 누르면 그 수업을 고칠 수 있어요. 지금 수업은 블루로 표시돼요.")
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
                    .padding(.horizontal, SDSpace.xs)
            }
        }
    }

    private func weekTable(columns: [[DisplayPeriod]], clock: Date) -> some View {
        let maxPeriod = max(columns.flatMap { $0.map(\.period) }.max() ?? 0, 1)
        let now = SDCalendar.minutesOfDay(clock)
        return HStack(alignment: .top, spacing: 4) {
            VStack(spacing: 4) {
                Color.clear.frame(width: 34, height: 40)
                ForEach(1...maxPeriod, id: \.self) { period in
                    VStack(spacing: 1) {
                        Text("\(period)")
                            .font(.sdNumber)
                            .foregroundStyle(Color.sdText)
                        Text(PeriodSettings.clock(app.periodSettings.range(for: period).start))
                            .font(.system(size: 9, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.sdSubText)
                    }
                    .frame(width: 34, height: 54)
                }
            }
            ForEach(Array(model.days.enumerated()), id: \.offset) { index, day in
                weekColumn(
                    day: day, periods: columns[index], maxPeriod: maxPeriod,
                    statuses: PeriodStatus.map(
                        for: columns[index], settings: app.periodSettings,
                        isToday: SDCalendar.isSameDay(day, clock), nowMinutes: now
                    ),
                    isToday: SDCalendar.isSameDay(day, clock)
                )
            }
        }
        .padding(SDSpace.s)
        .sdCard()
    }

    private func weekColumn(day: Date, periods: [DisplayPeriod], maxPeriod: Int, statuses: [Int: PeriodStatus], isToday: Bool) -> some View {
        VStack(spacing: 4) {
            VStack(spacing: 0) {
                Text(SDCalendar.string(day, "E"))
                    .font(.sdMicro)
                Text(SDCalendar.string(day, "d"))
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .monospacedDigit()
            }
            .foregroundStyle(isToday ? Color.white : Color.sdSecondaryText)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(isToday ? Color.sdHero : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            ForEach(1...maxPeriod, id: \.self) { period in
                weekCell(day: day, period: period, item: periods.first { $0.period == period }, status: statuses[period] ?? .normal)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func weekCell(day: Date, period: Int, item: DisplayPeriod?, status: PeriodStatus) -> some View {
        let isCurrent = status == .current
        let fill: Color = {
            guard item != nil else { return Color.sdFill.opacity(0.5) }
            return isCurrent ? Color.sdHero : Color.sdFill
        }()
        let marker: Color = item.map { SubjectColor.tone(index: $0.colorIndex, subject: $0.subject).ink } ?? .clear
        return Button {
            model.selectedDay = day
            if let item {
                edit(period: item.period, schoolSubject: schoolSubject(period: item.period))
            }
        } label: {
            Text(item?.subject ?? "")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isCurrent ? Color.white : Color.sdText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
                .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .top) {
                    if !isCurrent {
                        Capsule().fill(marker).frame(height: 3).padding(.horizontal, 8).padding(.top, 4)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(item == nil)
        .accessibilityLabel(item.map { "\(SDCalendar.string(day, "EEEE")) \(period)교시 \($0.subject)" } ?? "\(SDCalendar.string(day, "EEEE")) \(period)교시 수업 없음")
    }

    /// 점심시간 표시 (MY에서 설정한 값)
    private var lunchMarker: some View {
        let start = app.periodSettings.range(for: app.periodSettings.lunchAfterPeriod).end
        let end = start + app.periodSettings.lunchMinutes
        return HStack(spacing: SDSpace.m) {
            Text("점심")
                .font(.sdCaptionStrong)
                .frame(width: 44, alignment: .leading)
            Image(systemName: "fork.knife").font(.caption)
            Text("\(PeriodSettings.clock(start)) – \(PeriodSettings.clock(end))")
                .font(.sdCaption)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.sdSubText)
        .padding(.vertical, SDSpace.m)
        .padding(.horizontal, SDSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdFill.opacity(0.6))
        .accessibilityElement(children: .combine)
    }
}

/// 시간표 한 교시: 교시·시각 | 과목 색 막대 | 과목·교실. 줄 사이는 가는 선, 지금 수업만 블루로 칠한다.
private struct PeriodBlockRow: View {
    let item: DisplayPeriod
    let settings: PeriodSettings
    let status: PeriodStatus
    let nowMinutes: Int

    private var isCurrent: Bool { status == .current }
    private var isDone: Bool { status == .done }

    var body: some View {
        let range = settings.range(for: item)
        let tone = SubjectColor.tone(index: item.colorIndex, subject: item.subject)

        HStack(alignment: .center, spacing: SDSpace.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(item.period)교시")
                    .font(.sdCaptionStrong)
                    .foregroundStyle(isCurrent ? Color.sdPrimary : Color.sdSubText)
                Text(PeriodSettings.clock(range.start))
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(isCurrent ? Color.sdPrimary : (isDone ? Color.sdSubText : Color.sdText))
                    .lineLimit(1)
                    .fixedSize()
            }
            .monospacedDigit()
            .frame(minWidth: 48, alignment: .leading)

            Capsule()
                .fill(isCurrent ? Color.sdHero : (isDone ? Color.sdSeparator : tone.ink))
                .frame(width: 4, height: 38)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: SDSpace.xs) {
                    Text(item.subject)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isDone ? Color.sdSubText : Color.sdText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if item.isEdited {
                        Image(systemName: "pencil")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.sdSubText)
                            .accessibilityLabel("직접 수정함")
                    }
                }
                Text(([PeriodSettings.clock(range.start) + " – " + PeriodSettings.clock(range.end)] + [item.room, item.memo].filter { !$0.isEmpty }).joined(separator: " · "))
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSubText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: SDSpace.s)

            if isCurrent {
                Text("\(ClassMoment.durationText(max(range.end - nowMinutes, 0))) 남음")
                    .font(.sdCaptionStrong)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, SDSpace.s)
                    .padding(.vertical, 5)
                    .background(Color.sdHero, in: Capsule())
            } else if status == .next {
                SDTag(text: "다음", foreground: .sdPrimary, background: .sdPrimarySoft)
            } else if isDone {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.sdSubText.opacity(0.7))
                    .accessibilityLabel("끝남")
            }
        }
        .padding(.vertical, SDSpace.m)
        .padding(.horizontal, SDSpace.m)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(isCurrent ? Color.sdPrimarySoft : Color.clear, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
        .overlay(alignment: .bottom) {
            if !isCurrent {
                Rectangle().fill(Color.sdSeparator).frame(height: 1).padding(.leading, 76)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.period)교시 \(item.subject), \(settings.label(for: item))")
        .accessibilityValue(isCurrent ? "수업 중" : "")
    }
}

/// 오늘 시간표 위에 붙는 한 줄 요약: 지금 수업의 남은 시간, 또는 다음 수업까지 남은 시간
private struct NowBar: View {
    let moment: ClassMoment
    let settings: PeriodSettings

    var body: some View {
        switch moment {
        case .inClass(let current, let minutesLeft, _, let next):
            bar(
                title: "지금 \(current.period)교시 · \(current.subject)",
                detail: next.map { "다음 \($0.period)교시 \($0.subject) \(PeriodSettings.clock(settings.range(for: $0).start))" } ?? "오늘 마지막 수업",
                number: ClassMoment.durationText(minutesLeft), unit: "남음"
            )
        case .upcoming(let next, let minutesUntil, let isFirst):
            bar(
                title: (isFirst ? "첫 수업 " : "다음 ") + "\(next.period)교시 · \(next.subject)",
                detail: "\(PeriodSettings.clock(settings.range(for: next).start))에 시작해요",
                number: ClassMoment.durationText(minutesUntil), unit: "뒤"
            )
        case .finished:
            bar(title: "오늘 수업을 모두 마쳤어요", detail: "수고했어요.", number: nil, unit: "")
        case .noClass:
            EmptyView()
        }
    }

    private func bar(title: String, detail: String, number: String?, unit: String) -> some View {
        HStack(alignment: .center, spacing: SDSpace.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.sdSubStrong)
                    .foregroundStyle(Color.sdText)
                    .lineLimit(1)
                Text(detail)
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSecondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: SDSpace.s)
            if let number {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(number).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                    Text(unit).font(.sdCaptionStrong)
                }
                .foregroundStyle(Color.sdPrimary)
                .fixedSize()
            }
        }
        .padding(.horizontal, SDSpace.l)
        .padding(.vertical, SDSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdPrimarySoft, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
        .padding(.bottom, SDSpace.xs)
        .accessibilityElement(children: .combine)
    }
}
