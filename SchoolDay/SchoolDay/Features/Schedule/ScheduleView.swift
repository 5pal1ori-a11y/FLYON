import SwiftUI

@MainActor
@Observable
final class ScheduleViewModel {
    private(set) var month = SDCalendar.startOfMonth(Date())
    var selectedDate = SDCalendar.startOfDay(Date())
    private(set) var state: LoadState<[SchoolEvent]> = .loading
    private(set) var isStale = false
    private(set) var isTruncated = false

    var isCurrentMonth: Bool { SDCalendar.monthKey(month) == SDCalendar.monthKey(Date()) }

    /// 달력 칸. 앞쪽 빈칸은 nil. (일요일 시작)
    var cells: [Date?] {
        let leading = SDCalendar.calendar.component(.weekday, from: month) - 1
        let days = (0..<SDCalendar.daysInMonth(month)).map { Optional(SDCalendar.addDays($0, to: month)) }
        return Array(repeating: nil, count: leading) + days
    }

    func moveMonth(by offset: Int) {
        month = SDCalendar.addMonths(offset, to: month)
        selectedDate = isCurrentMonth ? SDCalendar.startOfDay(Date()) : month
        state = .loading
    }

    func goToday() {
        let current = SDCalendar.startOfMonth(Date())
        if SDCalendar.monthKey(current) != SDCalendar.monthKey(month) { state = .loading }
        month = current
        selectedDate = SDCalendar.startOfDay(Date())
    }

    func events(on date: Date, grade: Int, custom: [SchoolEvent]) -> [SchoolEvent] {
        let ymd = SDCalendar.ymd(date)
        return monthEvents(grade: grade, custom: custom).filter { $0.date == ymd }
    }

    /// 학교 일정(해당 학년) + 직접 등록한 일정
    func monthEvents(grade: Int, custom: [SchoolEvent]) -> [SchoolEvent] {
        let prefix = SDCalendar.monthKey(month)
        let school = (state.value ?? []).filter { $0.applies(toGrade: grade) }
        let mine = custom.filter { $0.date.hasPrefix(prefix) }
        return (school + mine).sorted { ($0.date, $0.name) < ($1.date, $1.name) }
    }

    func load(school: School, repository: SchoolRepository, force: Bool) async {
        let requested = month
        do {
            let fetched = try await repository.events(school: school, month: requested, force: force)
            guard requested == month else { return }
            isStale = fetched.isStale
            isTruncated = fetched.isTruncated
            state = .loaded(fetched.value)
        } catch is CancellationError {
            return
        } catch {
            guard requested == month else { return }
            if state.value == nil { state = .failed(error.localizedDescription) }
        }
    }
}

struct ScheduleView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @State private var model = ScheduleViewModel()
    @State private var retryCount = 0
    @State private var isAddingEvent = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private let weekdaySymbols = ["일", "월", "화", "수", "목", "금", "토"]

    private var reloadKey: String {
        "\(profile.school.id)|\(app.refreshToken)|\(SDCalendar.monthKey(model.month))|\(retryCount)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.l) {
                if model.isStale { SDNotice(kind: .stale) }
                if model.isTruncated { SDNotice(kind: .truncated) }
                calendarCard
                selectedDayCard
                monthListCard
            }
            .padding(.horizontal, SDSpace.xl)
            .padding(.bottom, SDSpace.xxl)
        }
        .background(Color.sdBackground)
        .navigationTitle("학사 일정")
        .navigationBarTitleDisplayMode(.large)
        .refreshable {
            await model.load(school: profile.school, repository: app.repository, force: true)
        }
        .task(id: reloadKey) {
            await model.load(school: profile.school, repository: app.repository, force: false)
        }
        .sensoryFeedback(.selection, trigger: model.selectedDate)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isAddingEvent = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("일정 추가")
            }
        }
        .sheet(isPresented: $isAddingEvent) {
            AddEventSheet(initialDate: model.selectedDate)
        }
        .onAppear {
            if DebugScreenshot.screen == "schedule-add" { isAddingEvent = true }
        }
    }

    // MARK: 월간 달력

    private var calendarCard: some View {
        SDCard(padding: SDSpace.l) {
            VStack(spacing: SDSpace.m) {
                SDPeriodBar(
                    title: SDCalendar.string(model.month, "yyyy년 M월"),
                    resetTitle: model.isCurrentMonth ? nil : "오늘",
                    onPrevious: { model.moveMonth(by: -1) },
                    onNext: { model.moveMonth(by: 1) },
                    onReset: { model.goToday() }
                )

                LazyVGrid(columns: columns, spacing: SDSpace.xs) {
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { index, symbol in
                        Text(symbol)
                            .font(.sdCaptionStrong)
                            .foregroundStyle(index == 0 ? Color.sdDanger : Color.sdSubText)
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .accessibilityHidden(true)
                    }
                    ForEach(Array(model.cells.enumerated()), id: \.offset) { _, date in
                        if let date {
                            dayCell(date)
                        } else {
                            Color.clear.frame(height: 48)
                        }
                    }
                }
            }
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let events = model.events(on: date, grade: profile.grade, custom: app.customEvents)
        let isSelected = SDCalendar.isSameDay(date, model.selectedDate)
        let isToday = SDCalendar.isSameDay(date, Date())
        let isRedDay = SDCalendar.weekdayIndex(date) == 7 || events.contains { $0.kind == .holiday }
        let kinds = Array(Set(events.map(\.kind))).sorted { $0.rawValue < $1.rawValue }.prefix(3)

        return Button {
            model.selectedDate = date
        } label: {
            VStack(spacing: 3) {
                Text(SDCalendar.string(date, "d"))
                    .font(.callout.weight(isSelected || isToday ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(
                        isSelected ? Color.white : (isToday ? Color.sdPrimary : (isRedDay ? Color.sdDanger : Color.sdText))
                    )
                    .frame(width: 34, height: 34)
                    .background(isSelected ? Color.sdPrimary : Color.clear, in: Circle())
                HStack(spacing: 3) {
                    ForEach(Array(kinds), id: \.self) { kind in
                        Circle().fill(kind.color).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            SDCalendar.string(date, "M월 d일 EEEE") + (events.isEmpty ? "" : ", 일정 \(events.count)개")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: 선택한 날짜

    private var selectedDayCard: some View {
        SDCard {
            VStack(alignment: .leading, spacing: SDSpace.m) {
                Text(SDCalendar.string(model.selectedDate, "M월 d일 EEEE"))
                    .font(.sdCardTitle)
                    .foregroundStyle(Color.sdText)
                switch model.state {
                case .loading:
                    SDLoading()
                case .failed(let message):
                    SDStateMessage(
                        systemImage: "exclamationmark.triangle", title: "일정을 불러오지 못했어요",
                        message: message, retry: { retryCount += 1 }
                    )
                case .loaded:
                    let events = model.events(on: model.selectedDate, grade: profile.grade, custom: app.customEvents)
                    if events.isEmpty {
                        Text("등록된 일정이 없어요")
                            .font(.sdBody)
                            .foregroundStyle(Color.sdSubText)
                    } else {
                        ForEach(events) { event in
                            HStack(spacing: SDSpace.m) {
                                Circle().fill(event.kind.color).frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.name).font(.sdBodyStrong).foregroundStyle(Color.sdText)
                                    Text(event.detail.isEmpty ? event.kind.title : "\(event.kind.title) · \(event.detail)")
                                        .font(.sdCaption)
                                        .foregroundStyle(Color.sdSubText)
                                }
                                .accessibilityElement(children: .combine)
                                Spacer(minLength: SDSpace.s)
                                if event.isCustom {
                                    Button(role: .destructive) {
                                        app.deleteCustomEvent(event)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(Color.sdSubText)
                                            .frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(event.name) 삭제")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 이번 달 전체

    @ViewBuilder
    private var monthListCard: some View {
        let events = model.monthEvents(grade: profile.grade, custom: app.customEvents)
        if !events.isEmpty {
            SDCard {
                VStack(alignment: .leading, spacing: SDSpace.m) {
                    Text(SDCalendar.string(model.month, "M월 일정"))
                        .font(.sdCardTitle)
                        .foregroundStyle(Color.sdText)
                    ForEach(events) { event in
                        EventRow(event: event, today: Date())
                    }
                }
            }
        }
    }
}

// MARK: - 일정 직접 등록

struct AddEventSheet: View {
    let initialDate: Date

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var note = ""
    @State private var date = Date()
    @FocusState private var isTitleFocused: Bool

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("일정 이름", text: $title)
                        .focused($isTitleFocused)
                    DatePicker("날짜", selection: $date, displayedComponents: .date)
                        .environment(\.timeZone, SDCalendar.timeZone)
                        .environment(\.locale, SDCalendar.locale)
                }
                Section {
                    TextField("메모 (선택)", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                } footer: {
                    Text("직접 등록한 일정은 이 기기에만 저장돼요.")
                }
            }
            .navigationTitle("일정 추가")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        app.addCustomEvent(
                            date: date, title: trimmedTitle,
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                        dismiss()
                    }
                    .disabled(trimmedTitle.isEmpty)
                }
            }
            .onAppear {
                date = initialDate
                isTitleFocused = true
            }
        }
    }
}
