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
    @State private var detailEvent: SchoolEvent?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private let weekdaySymbols = ["일", "월", "화", "수", "목", "금", "토"]

    private var reloadKey: String {
        "\(profile.school.id)|\(app.refreshToken)|\(SDCalendar.monthKey(model.month))|\(retryCount)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.xxl) {
                VStack(alignment: .leading, spacing: SDSpace.l) {
                    if model.isStale { SDNotice(kind: .stale) }
                    if model.isTruncated { SDNotice(kind: .truncated) }
                    calendar
                }
                selectedDaySection
                monthSection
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
        .sheet(item: $detailEvent) { event in
            EventDetailSheet(event: event)
        }
        .onAppear {
            if DebugScreenshot.screen == "schedule-add" { isAddingEvent = true }
        }
    }

    // MARK: 월간 달력

    private var calendar: some View {
        VStack(spacing: SDSpace.m) {
            SDPeriodBar(
                title: SDCalendar.string(model.month, "yyyy년 M월"),
                resetTitle: model.isCurrentMonth ? nil : "오늘",
                onPrevious: { model.moveMonth(by: -1) },
                onNext: { model.moveMonth(by: 1) },
                onReset: { model.goToday() }
            )

            VStack(spacing: SDSpace.xs) {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { index, symbol in
                        Text(symbol)
                            .font(.sdMicro)
                            .foregroundStyle(index == 0 ? Color.sdDanger.opacity(0.8) : Color.sdSubText)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .accessibilityHidden(true)
                    }
                }
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(Array(model.cells.enumerated()), id: \.offset) { _, date in
                        if let date {
                            dayCell(date)
                        } else {
                            Color.clear.frame(height: 50)
                        }
                    }
                }
            }
            .padding(.horizontal, SDSpace.s)
            .padding(.vertical, SDSpace.m)
            .sdCard()

            legend
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let events = model.events(on: date, grade: profile.grade, custom: app.customEvents)
        let isSelected = SDCalendar.isSameDay(date, model.selectedDate)
        let isToday = SDCalendar.isSameDay(date, Date())
        let isRedDay = SDCalendar.weekdayIndex(date) == 7 || events.contains { $0.kind == .holiday }
        let kinds = Array(Array(Set(events.map(\.kind))).sorted { $0.rawValue < $1.rawValue }.prefix(3))
        let textColor: Color = isSelected ? .white : (isToday ? .sdPrimary : (isRedDay ? .sdDanger : .sdText))

        return Button {
            model.selectedDate = date
        } label: {
            VStack(spacing: 4) {
                Text(SDCalendar.string(date, "d"))
                    .font(.system(.callout, design: .rounded, weight: isSelected || isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(textColor)
                    .frame(width: 34, height: 34)
                    .background(isSelected ? Color.sdHero : Color.clear, in: Circle())
                    .overlay {
                        if isToday && !isSelected {
                            Circle().strokeBorder(Color.sdPrimary, lineWidth: 1.5)
                        }
                    }
                // 일정이 있는 날: 유형별 색 막대
                HStack(spacing: 2) {
                    ForEach(kinds, id: \.self) { kind in
                        Capsule().fill(kind.color).frame(width: kinds.count == 1 ? 14 : 7, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            SDCalendar.string(date, "M월 d일 EEEE") + (events.isEmpty ? "" : ", 일정 \(events.count)개")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// 이번 달에 실제로 있는 일정 유형만 범례로 보여준다.
    @ViewBuilder
    private var legend: some View {
        let kinds = Array(Set(model.monthEvents(grade: profile.grade, custom: app.customEvents).map(\.kind)))
            .sorted { $0.rawValue < $1.rawValue }
        if !kinds.isEmpty {
            SDFlowLayout(spacing: SDSpace.m) {
                ForEach(kinds, id: \.self) { kind in
                    HStack(spacing: SDSpace.xs) {
                        Capsule().fill(kind.color).frame(width: 10, height: 4)
                        Text(kind.title).font(.sdCaption).foregroundStyle(Color.sdSubText)
                    }
                }
            }
            .padding(.horizontal, SDSpace.xs)
            .accessibilityHidden(true)
        }
    }

    // MARK: 선택한 날짜

    private var selectedDaySection: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            SDSectionHeader(title: SDCalendar.string(model.selectedDate, "M월 d일 EEEE"))

            switch model.state {
            case .loading:
                SDCard { SDLoading() }
            case .failed(let message):
                SDCard {
                    SDStateMessage(
                        systemImage: "exclamationmark.triangle", title: "일정을 불러오지 못했어요",
                        message: message, retry: { retryCount += 1 }
                    )
                }
            case .loaded:
                let events = model.events(on: model.selectedDate, grade: profile.grade, custom: app.customEvents)
                VStack(spacing: 0) {
                    if events.isEmpty {
                        Text("등록된 일정이 없어요")
                            .font(.sdSub)
                            .foregroundStyle(Color.sdSubText)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    } else {
                        ForEach(events) { event in
                            dayEventRow(event)
                            Rectangle().fill(Color.sdSeparator).frame(height: 1)
                        }
                    }
                    Button {
                        isAddingEvent = true
                    } label: {
                        Label("이 날짜에 일정 추가", systemImage: "plus")
                            .font(.sdSubStrong)
                            .foregroundStyle(Color.sdPrimary)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, SDSpace.l)
                .padding(.vertical, SDSpace.xs)
                .sdCard()
            }
        }
    }

    private func dayEventRow(_ event: SchoolEvent) -> some View {
        HStack(spacing: SDSpace.m) {
            // 누르면 상세 (직접 등록한 일정은 상세에서 수정·삭제)
            Button {
                detailEvent = event
            } label: {
                HStack(spacing: SDSpace.m) {
                    Capsule().fill(event.kind.color).frame(width: 4, height: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.name)
                            .font(.sdBodyStrong)
                            .foregroundStyle(Color.sdText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if !event.detail.isEmpty {
                            Text(event.detail)
                                .font(.sdCaption)
                                .foregroundStyle(Color.sdSecondaryText)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: SDSpace.s)
                    SDTag(text: event.kind.title, foreground: event.kind.tone.ink, background: event.kind.tone.fill)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(event.name), \(event.kind.title)")
            .accessibilityHint("일정 자세히 보기")
            if event.isCustom {
                Button(role: .destructive) {
                    app.deleteCustomEvent(event)
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(Color.sdSubText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(event.name) 삭제")
            }
        }
        .padding(.vertical, SDSpace.m)
        .frame(minHeight: 60)
        .accessibilityElement(children: .contain)
    }

    // MARK: 이번 달 전체

    @ViewBuilder
    private var monthSection: some View {
        let groups = EventGroup.make(from: model.monthEvents(grade: profile.grade, custom: app.customEvents))
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: SDSpace.m) {
                SDSectionHeader(title: SDCalendar.string(model.month, "M월 일정"), detail: "\(groups.count)개")
                EventGroupList(groups: groups)
            }
        }
    }
}

// MARK: - 일정 직접 등록

struct AddEventSheet: View {
    let initialDate: Date
    /// 값이 있으면 그 일정을 고친다.
    var editing: SchoolEvent? = nil
    /// 저장한 뒤 부르는 동작 (상세 화면에서 열었을 때 상세까지 닫기 위해)
    var onSaved: (() -> Void)? = nil

    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var note = ""
    @State private var date = Date()
    @State private var kind: EventKind = .personal
    @State private var isLoaded = false
    @FocusState private var isTitleFocused: Bool

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        SDSheet(
            title: editing == nil ? "일정 추가" : "일정 수정",
            primaryTitle: "저장", isPrimaryEnabled: !trimmedTitle.isEmpty, onPrimary: save
        ) {
            SDFieldGroup {
                TextField("일정 이름", text: $title)
                    .font(.sdBodyStrong)
                    .focused($isTitleFocused)
                    .submitLabel(.done)
                    .frame(minHeight: 52)
                SDMenuDivider(inset: 0)
                DatePicker("날짜", selection: $date, displayedComponents: .date)
                    .environment(\.timeZone, SDCalendar.timeZone)
                    .environment(\.locale, SDCalendar.locale)
                    .frame(minHeight: 52)
                SDMenuDivider(inset: 0)
                TextField("메모 (선택)", text: $note, axis: .vertical)
                    .lineLimit(1...3)
                    .frame(minHeight: 52)
            }

            // 자주 고르는 날짜는 한 번에
            HStack(spacing: SDSpace.s) {
                ForEach(quickDates, id: \.title) { item in
                    SDChip(title: item.title, isSelected: SDCalendar.isSameDay(item.date, date)) {
                        date = item.date
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, -SDSpace.s)

            SDFieldGroup(label: "유형") {
                SDFlowLayout(spacing: SDSpace.s) {
                    ForEach(EventKind.userSelectable, id: \.self) { item in
                        Button {
                            kind = item
                        } label: {
                            HStack(spacing: 6) {
                                Capsule().fill(item.color).frame(width: 10, height: 4)
                                Text(item.title)
                                    .font(.sdCaptionStrong)
                                    .foregroundStyle(kind == item ? item.tone.ink : Color.sdSecondaryText)
                            }
                            .padding(.horizontal, SDSpace.m)
                            .frame(minHeight: 34)
                            .background(kind == item ? item.tone.fill : Color.sdFill, in: Capsule())
                            .overlay {
                                if kind == item { Capsule().strokeBorder(item.tone.ink.opacity(0.5), lineWidth: 1) }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(kind == item ? .isSelected : [])
                    }
                }
                .padding(.vertical, SDSpace.s)
            }

            Text("직접 등록한 일정은 달력에 색으로 표시되고, 이 기기에만 저장돼요.")
                .font(.sdCaption)
                .foregroundStyle(Color.sdSubText)
                .padding(.horizontal, SDSpace.xs)

            if let editing {
                Button("일정 삭제", role: .destructive) {
                    app.deleteCustomEvent(editing)
                    finish()
                }
                .font(.sdSubStrong)
                .foregroundStyle(Color.sdDanger)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .presentationDetents([.large])
        .onAppear {
            guard !isLoaded else { return }
            isLoaded = true
            if let editing {
                title = editing.name
                note = editing.detail
                date = SDCalendar.date(fromYMD: editing.date) ?? initialDate
                kind = editing.kind
            } else {
                date = initialDate
                // 스크린샷에서는 키보드가 화면을 가리지 않게 포커스를 주지 않는다.
                isTitleFocused = DebugScreenshot.screen == nil
            }
        }
    }

    private var quickDates: [(title: String, date: Date)] {
        let today = SDCalendar.startOfDay(Date())
        return [
            ("오늘", today),
            ("내일", SDCalendar.addDays(1, to: today)),
            ("다음 주 월요일", SDCalendar.addDays(7, to: SDCalendar.startOfWeek(today))),
        ]
    }

    private func save() {
        let memo = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let editing {
            app.updateCustomEvent(editing, date: date, title: trimmedTitle, note: memo, kind: kind)
        } else {
            app.addCustomEvent(date: date, title: trimmedTitle, note: memo, kind: kind)
        }
        finish()
    }

    private func finish() {
        if let onSaved {
            onSaved()
        } else {
            dismiss()
        }
    }
}

// MARK: - 일정 상세

struct EventDetailSheet: View {
    let event: SchoolEvent

    @Environment(\.dismiss) private var dismiss
    @State private var isEditing = false

    private var date: Date? { SDCalendar.date(fromYMD: event.date) }

    private var dday: String {
        guard let date else { return "" }
        let days = SDCalendar.calendar.dateComponents([.day], from: SDCalendar.startOfDay(Date()), to: date).day ?? 0
        if days == 0 { return "오늘" }
        return days > 0 ? "D-\(days)" : "\(-days)일 지남"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.l) {
            HStack(spacing: SDSpace.s) {
                SDTag(text: event.kind.title, foreground: event.kind.tone.ink, background: event.kind.tone.fill)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.sdSecondaryText)
                        .frame(width: 32, height: 32)
                        .background(Color.sdFill, in: Circle())
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("닫기")
            }

            Text(event.name)
                .font(.title2.weight(.bold))
                .foregroundStyle(Color.sdText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: SDSpace.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(date.map { SDCalendar.string($0, "yyyy년 M월 d일 EEEE") } ?? event.date)
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdText)
                    Text(event.isCustom ? "직접 등록한 일정" : "학교 학사 일정")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                }
                Spacer()
                Text(dday)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(dday == "오늘" ? Color.sdPrimary : Color.sdText)
            }
            .padding(SDSpace.l)
            .sdCard()

            if !event.detail.isEmpty {
                Text(event.detail)
                    .font(.sdBody)
                    .foregroundStyle(Color.sdSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            if event.isCustom {
                Button("일정 수정") { isEditing = true }
                    .buttonStyle(SDPrimaryButtonStyle())
            }
        }
        .padding(SDSpace.xl)
        .background(Color.sdBackground)
        .presentationBackground(Color.sdBackground)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isEditing) {
            AddEventSheet(initialDate: date ?? Date(), editing: event, onSaved: {
                isEditing = false
                dismiss()
            })
        }
    }
}
