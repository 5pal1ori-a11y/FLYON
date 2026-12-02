import SwiftUI

@MainActor
@Observable
final class MealViewModel {
    enum Phase { case loading, ready, failed(String) }

    var selectedDate = SDCalendar.startOfDay(Date())
    /// 선택한 식사 종류 (1 조식, 2 중식, 3 석식)
    var selectedType = 2
    private(set) var phase: Phase = .loading
    private(set) var isStale = false
    private(set) var isTruncated = false
    private var mealsByDate: [String: [Meal]] = [:]
    /// 가장 최근에 받아 온 시각 (화면 아래 "갱신" 표시)
    private(set) var updatedAt: Date?
    private var loadedMonths: Set<String> = []

    var weekDays: [Date] { SDCalendar.schoolWeek(startingAt: SDCalendar.startOfWeek(selectedDate)) }
    var isToday: Bool { SDCalendar.isSameDay(selectedDate, Date()) }
    var isThisWeek: Bool {
        SDCalendar.isSameDay(SDCalendar.startOfWeek(selectedDate), SDCalendar.startOfWeek(Date()))
    }

    func meals(on date: Date) -> [Meal] { mealsByDate[SDCalendar.ymd(date)] ?? [] }

    /// 선택한 종류가 그날 없으면 점심, 그것도 없으면 첫 번째 식사.
    func meal(on date: Date) -> Meal? {
        let list = meals(on: date)
        return list.first { $0.typeCode == selectedType } ?? list.first { $0.typeCode == 2 } ?? list.first
    }

    func move(days: Int) {
        selectedDate = SDCalendar.addDays(days, to: selectedDate)
    }

    func moveMonth(by months: Int) {
        let target = SDCalendar.addMonths(months, to: SDCalendar.startOfMonth(selectedDate))
        // 이번 달로 돌아오면 오늘을, 아니면 그 달 1일을 고른다.
        selectedDate = SDCalendar.monthKey(target) == SDCalendar.monthKey(Date()) ? SDCalendar.startOfDay(Date()) : target
    }

    var isThisMonth: Bool { SDCalendar.monthKey(selectedDate) == SDCalendar.monthKey(Date()) }

    func goToday() {
        selectedDate = SDCalendar.startOfDay(Date())
    }

    private var contextKey = ""

    /// 화면에 필요한 날짜들이 속한 달을 불러온다. (주간 보기는 두 달에 걸칠 수 있다)
    /// `contextKey`(학교·새로고침 토큰)가 바뀌면 이전에 불러온 내용을 버린다.
    func load(dates: [Date], school: School, repository: SchoolRepository, contextKey: String, force: Bool) async {
        if contextKey != self.contextKey {
            self.contextKey = contextKey
            mealsByDate = [:]
            loadedMonths = []
            isStale = false
            isTruncated = false
            phase = .loading
        }
        var months: [String: Date] = [:]
        for date in dates { months[SDCalendar.monthKey(date)] = date }
        let needed = months.filter { force || !loadedMonths.contains($0.key) }
        guard !needed.isEmpty else {
            phase = .ready
            return
        }
        if !force { phase = .loading }
        do {
            for (key, date) in needed.sorted(by: { $0.key < $1.key }) {
                let fetched = try await repository.meals(school: school, month: date, force: force)
                if fetched.isStale { isStale = true }
                if fetched.isTruncated { isTruncated = true }
                updatedAt = max(updatedAt ?? fetched.fetchedAt, fetched.fetchedAt)
                let prefix = key
                mealsByDate = mealsByDate.filter { !$0.key.hasPrefix(prefix) }
                for (day, list) in Dictionary(grouping: fetched.value, by: \.date) {
                    mealsByDate[day] = list.sorted { $0.typeCode < $1.typeCode }
                }
                loadedMonths.insert(key)
            }
            phase = .ready
        } catch is CancellationError {
            return
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

struct MealView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @State private var model = MealViewModel()
    @State private var retryCount = 0

    private var weekStart: Date { SDCalendar.startOfWeek(model.selectedDate) }

    /// 월~일 7일. 주말에 급식이 나오는 학교(기숙사 등)도 있어 7일을 모두 보여준다.
    private var weekDates: [Date] { (0..<7).map { SDCalendar.addDays($0, to: weekStart) } }

    private var monthDates: [Date] {
        let first = SDCalendar.startOfMonth(model.selectedDate)
        return (0..<SDCalendar.daysInMonth(first)).map { SDCalendar.addDays($0, to: first) }
    }

    private var visibleDates: [Date] { app.mealMode == .monthly ? monthDates : weekDates }

    private var contextKey: String { "\(profile.school.id)|\(app.refreshToken)" }

    private var reloadKey: String {
        let months = Set(visibleDates.map(SDCalendar.monthKey)).sorted().joined(separator: ",")
        return "\(contextKey)|\(months)|\(retryCount)"
    }

    private var weekTitle: String {
        let end = SDCalendar.addDays(6, to: weekStart)
        let sameMonth = SDCalendar.monthKey(weekStart) == SDCalendar.monthKey(end)
        return "\(SDCalendar.string(weekStart, "M월 d일")) – \(SDCalendar.string(end, sameMonth ? "d일" : "M월 d일"))"
    }

    private var shareMeal: Meal? {
        guard app.mealMode == .daily, case .ready = model.phase else { return nil }
        return model.meal(on: model.selectedDate)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.l) {
                    Text(profile.school.name)
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.horizontal, SDSpace.xs)
                        .padding(.top, -SDSpace.s)

                    Picker("보기 방식", selection: Binding(get: { app.mealMode }, set: { app.mealMode = $0 })) {
                        ForEach(MealMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    navigator

                    if model.isStale { SDNotice(kind: .stale) }
                    if model.isTruncated { SDNotice(kind: .truncated) }

                    switch model.phase {
                    case .loading:
                        SDCard { SDLoading() }
                    case .failed(let message):
                        SDCard {
                            SDStateMessage(
                                systemImage: "exclamationmark.triangle", title: "급식을 불러오지 못했어요",
                                message: message, retry: { retryCount += 1 }
                            )
                        }
                    case .ready:
                        switch app.mealMode {
                        case .daily: daily
                        case .weekly: weekly
                        case .monthly: monthly
                        }
                        sourceLine
                    }
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.bottom, SDSpace.xxl)
            }
            .background(Color.sdGrouped)
            .navigationTitle("급식")
            .toolbar {
                if let meal = shareMeal {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: shareText(for: meal)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("급식 공유하기")
                    }
                }
            }
            .refreshable {
                await model.load(dates: visibleDates, school: profile.school, repository: app.repository, contextKey: contextKey, force: true)
            }
            .task(id: reloadKey) {
                await model.load(dates: visibleDates, school: profile.school, repository: app.repository, contextKey: contextKey, force: false)
            }
            .onAppear {
                if DebugScreenshot.screen == "meal-monthly" { app.mealMode = .monthly }
            }
            .sensoryFeedback(.selection, trigger: model.selectedDate)
        }
    }

    // MARK: 날짜 이동 (보기 방식마다 하루 · 한 주 · 한 달)

    @ViewBuilder
    private var navigator: some View {
        switch app.mealMode {
        case .daily:
            VStack(spacing: SDSpace.s) {
                SDPeriodBar(
                    title: SDCalendar.string(model.selectedDate, "M월 d일 EEEE"),
                    resetTitle: model.isToday ? nil : "오늘",
                    onPrevious: { model.move(days: -1) },
                    onNext: { model.move(days: 1) },
                    onReset: { model.goToday() }
                )
                SDWeekStrip(days: weekDates, selected: model.selectedDate, marked: markedDays(weekDates)) {
                    model.selectedDate = $0
                }
            }
        case .weekly:
            SDPeriodBar(
                title: weekTitle,
                resetTitle: model.isThisWeek ? nil : "이번 주",
                onPrevious: { model.move(days: -7) },
                onNext: { model.move(days: 7) },
                onReset: { model.goToday() }
            )
        case .monthly:
            SDPeriodBar(
                title: SDCalendar.string(model.selectedDate, "yyyy년 M월"),
                resetTitle: model.isThisMonth ? nil : "이번 달",
                onPrevious: { model.moveMonth(by: -1) },
                onNext: { model.moveMonth(by: 1) },
                onReset: { model.goToday() }
            )
        }
    }

    private func markedDays(_ dates: [Date]) -> Set<String> {
        Set(dates.filter { model.meal(on: $0) != nil }.map(SDCalendar.ymd))
    }

    private func shareText(for meal: Meal) -> String {
        let date = SDCalendar.date(fromYMD: meal.date).map { SDCalendar.string($0, "M월 d일 EEEE") } ?? meal.date
        var lines = ["\(profile.school.name) \(date) \(meal.displayTypeName)"]
        lines += meal.dishes.map { "· " + $0.name }
        if let calories = meal.calories { lines.append(calories) }
        return lines.joined(separator: "\n")
    }

    /// 데이터 출처와 갱신 시각
    private var sourceLine: some View {
        HStack(spacing: 4) {
            Image(systemName: "info.circle")
            Text("나이스 교육정보 개방 포털" + (model.updatedAt.map { " · \(SDCalendar.string($0, "M월 d일 HH:mm")) 갱신" } ?? ""))
        }
        .font(.caption)
        .foregroundStyle(Color.sdSubText)
        .padding(.horizontal, SDSpace.xs)
    }

    // MARK: 일간

    @ViewBuilder
    private var daily: some View {
        mealDay(model.selectedDate)
    }

    @ViewBuilder
    private func mealDay(_ date: Date) -> some View {
        let meals = model.meals(on: date)
        if let primary = model.meal(on: date) {
            // 아침 · 점심 · 저녁을 차례로 보여 준다. (학교에 따라 점심만 있는 날이 대부분)
            ForEach(meals) { meal in
                MealMenu(meal: meal, showsHint: meal.id == meals.last?.id)
            }
            MealFacts(meal: primary)
        } else {
            emptyDay
        }
    }

    /// 급식이 없는 날. 같은 주에 급식이 있는 가장 가까운 날로 바로 갈 수 있게 한다.
    private var emptyDay: some View {
        let candidates = weekDates.filter { model.meal(on: $0) != nil }
        let nearest = candidates.min {
            abs($0.timeIntervalSince(model.selectedDate)) < abs($1.timeIntervalSince(model.selectedDate))
        }
        return VStack(spacing: SDSpace.m) {
            SDIconTile(systemImage: "fork.knife", size: 64, shape: .circle)
                .padding(.bottom, SDSpace.xs)
            Text("등록된 급식 정보가 없어요")
                .font(.sdCardTitle)
                .foregroundStyle(Color.sdText)
            Text(
                SDCalendar.string(model.selectedDate, "M월 d일 EEEE")
                    + (nearest == nil ? "\n방학이거나 이번 주에는 등록된 급식이 없어요." : "\n주말·공휴일이거나 아직 등록되지 않았을 수 있어요.")
            )
            .font(.sdCaption)
            .foregroundStyle(Color.sdSubText)
            .multilineTextAlignment(.center)
            if let nearest {
                Button("\(SDCalendar.string(nearest, "M월 d일 EEEE")) 급식 보기") {
                    model.selectedDate = nearest
                }
                .font(.sdSubStrong)
                .foregroundStyle(Color.sdPrimary)
                .padding(.horizontal, SDSpace.l)
                .frame(minHeight: 44)
                .background(Color.sdPrimarySoft, in: Capsule())
                .padding(.top, SDSpace.xs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SDSpace.xxl)
        .padding(.horizontal, SDSpace.l)
        .sdCard()
    }

    // MARK: 주간

    private var weekly: some View {
        // 급식이 있는 날만 보여준다. 평일은 없어도 "없어요"로 표시한다.
        let days = weekDates.filter { !SDCalendar.isWeekend($0) || model.meal(on: $0) != nil }
        return VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element) { index, day in
                Button {
                    model.selectedDate = day
                    app.mealMode = .daily
                } label: {
                    WeeklyMealRow(day: day, meals: model.meals(on: day))
                }
                .buttonStyle(.plain)
                if index < days.count - 1 {
                    Rectangle().fill(Color.sdSeparator).frame(height: 1).padding(.leading, 72)
                }
            }
        }
        .padding(.vertical, SDSpace.xs)
        .sdCard()
    }

    // MARK: 월간

    @ViewBuilder
    private var monthly: some View {
        MealMonthGrid(month: SDCalendar.startOfMonth(model.selectedDate), selected: model.selectedDate,
                      marked: markedDays(monthDates)) { model.selectedDate = $0 }
        HStack {
            Text(SDCalendar.string(model.selectedDate, "M월 d일 EEEE"))
                .font(.sdSection)
                .foregroundStyle(Color.sdText)
            Spacer()
        }
        .padding(.horizontal, SDSpace.xs)
        .padding(.top, SDSpace.xs)
        mealDay(model.selectedDate)
    }
}

// MARK: - 월간 달력

private struct MealMonthGrid: View {
    let month: Date
    let selected: Date
    let marked: Set<String>
    let onSelect: (Date) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private let symbols = ["일", "월", "화", "수", "목", "금", "토"]

    private var cells: [Date?] {
        let leading = SDCalendar.calendar.component(.weekday, from: month) - 1
        let days = (0..<SDCalendar.daysInMonth(month)).map { Optional(SDCalendar.addDays($0, to: month)) }
        return Array(repeating: nil, count: leading) + days
    }

    var body: some View {
        VStack(spacing: SDSpace.xs) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { index, symbol in
                    Text(symbol)
                        .font(.sdMicro)
                        .foregroundStyle(index == 0 ? Color.sdDanger.opacity(0.8) : Color.sdSubText)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                    if let date {
                        cell(date)
                    } else {
                        Color.clear.frame(height: 46)
                    }
                }
            }
        }
        .padding(SDSpace.s)
        .sdCard()
    }

    private func cell(_ date: Date) -> some View {
        let isSelected = SDCalendar.isSameDay(date, selected)
        let isToday = SDCalendar.isSameDay(date, Date())
        let hasMeal = marked.contains(SDCalendar.ymd(date))
        return Button {
            onSelect(date)
        } label: {
            VStack(spacing: 3) {
                Text(SDCalendar.string(date, "d"))
                    .font(.system(.callout, design: .rounded, weight: isSelected || isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Color.sdPrimary : (hasMeal ? Color.sdText : Color.sdSubText)))
                    .frame(width: 34, height: 34)
                    .background(isSelected ? Color.sdHero : Color.clear, in: Circle())
                    .overlay {
                        if isToday && !isSelected { Circle().strokeBorder(Color.sdPrimary, lineWidth: 1.5) }
                    }
                Circle()
                    .fill(hasMeal ? SubjectColor.palette[2].ink : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SDCalendar.string(date, "M월 d일 EEEE") + (hasMeal ? ", 급식 있음" : ", 급식 없음"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 메뉴 (가장 중요한 정보)

private struct MealMenu: View {
    let meal: Meal
    var showsHint = true
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: SDSpace.s) {
                    SDIconTile(systemImage: meal.systemImage, size: 34, shape: .circle)
                    Text(meal.displayTypeName)
                        .font(.sdSection)
                        .foregroundStyle(Color.sdText)
                    Spacer()
                    // 칼로리는 보조 정보
                    if let calories = meal.calories {
                        Text(calories)
                            .font(.sdCaption)
                            .monospacedDigit()
                            .foregroundStyle(Color.sdSubText)
                    }
                }
                .padding(.bottom, SDSpace.m)
                Rectangle().fill(Color.sdSeparator).frame(height: 1)

                if meal.dishes.isEmpty {
                    Text("메뉴 정보가 없어요").font(.sdBody).foregroundStyle(Color.sdSubText)
                        .padding(.vertical, SDSpace.m)
                } else {
                    ForEach(Array(meal.dishes.enumerated()), id: \.element.id) { index, dish in
                        let mark = app.mark(for: dish.name)
                        Menu {
                            Button {
                                app.setMark(mark == .favorite ? .none : .favorite, for: dish.name)
                            } label: {
                                Label(mark == .favorite ? "좋아하는 메뉴에서 빼기" : "좋아하는 메뉴", systemImage: "heart")
                            }
                            Button {
                                app.setMark(mark == .disliked ? .none : .disliked, for: dish.name)
                            } label: {
                                Label(mark == .disliked ? "싫어하는 메뉴에서 빼기" : "싫어하는 메뉴", systemImage: "hand.thumbsdown")
                            }
                        } label: {
                            // 줄 사이 선 없이 넉넉한 행간으로 메뉴만 읽히게 한다. 알레르기는 오른쪽 작은 번호.
                            DishRow(dish: dish, mark: mark, allergens: .numbers)
                                .padding(.vertical, 9)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, index == 0 ? SDSpace.s : 0)
                    }
                }
            }
            .padding(.horizontal, SDSpace.l)
            .padding(.top, SDSpace.l)
            .padding(.bottom, SDSpace.s)
            .sdCard()

            if showsHint {
                Text("메뉴 오른쪽 숫자는 알레르기 유발 식품 번호예요. 메뉴를 누르면 좋아하는 메뉴 · 싫어하는 메뉴로 표시할 수 있어요.")
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
                    .padding(.horizontal, SDSpace.xs)
            }
        }
    }
}

// MARK: - 부가 정보 (알레르기 · 영양 · 원산지)

private struct MealFacts: View {
    let meal: Meal
    @State private var showsNutrients = false
    @State private var showsOrigins = false

    var body: some View {
        if !meal.allergenCodes.isEmpty {
            VStack(alignment: .leading, spacing: SDSpace.m) {
                SDSectionHeader(title: "이 식단의 알레르기 유발 식품", detail: "\(meal.allergenCodes.count)가지")
                SDFlowLayout(spacing: 6) {
                    ForEach(meal.allergenCodes, id: \.self) { code in
                        Text("\(code) \(Allergen.name(code))")
                            .font(.sdCaptionStrong)
                            .monospacedDigit()
                            .foregroundStyle(Color.sdSecondaryText)
                            .padding(.horizontal, SDSpace.m)
                            .frame(minHeight: 30)
                            .background(Color.sdSurface, in: Capsule())
                    }
                }
                .padding(.horizontal, SDSpace.xs)
            }
            .padding(.top, SDSpace.m)
        }

        if !meal.nutrients.isEmpty || !meal.origins.isEmpty {
            VStack(spacing: 0) {
                if !meal.nutrients.isEmpty {
                    fold("영양 정보", lines: meal.nutrients, isExpanded: $showsNutrients)
                }
                if !meal.nutrients.isEmpty && !meal.origins.isEmpty {
                    Rectangle().fill(Color.sdSeparator).frame(height: 1)
                }
                if !meal.origins.isEmpty {
                    fold("원산지 정보", lines: meal.origins, isExpanded: $showsOrigins)
                }
            }
            .padding(.horizontal, SDSpace.l)
            .sdCard()
            .padding(.top, SDSpace.s)
        }
    }

    private func fold(_ title: String, lines: [String], isExpanded: Binding<Bool>) -> some View {
        DisclosureGroup(isExpanded: isExpanded) {
            VStack(alignment: .leading, spacing: SDSpace.s) {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSecondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.bottom, SDSpace.m)
        } label: {
            Text(title)
                .font(.sdBody)
                .foregroundStyle(Color.sdText)
                .frame(minHeight: 52)
        }
        .tint(Color.sdSubText)
    }
}

// MARK: - 주간 한 줄

private struct WeeklyMealRow: View {
    let day: Date
    let meals: [Meal]

    private var isToday: Bool { SDCalendar.isSameDay(day, Date()) }

    var body: some View {
        HStack(alignment: .top, spacing: SDSpace.l) {
            VStack(spacing: 2) {
                Text(SDCalendar.string(day, "E"))
                    .font(.sdMicro)
                    .foregroundStyle(isToday ? Color.sdPrimary : Color.sdSubText)
                Text(SDCalendar.string(day, "d"))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.sdPrimary : Color.sdText)
            }
            .frame(width: 40)

            VStack(alignment: .leading, spacing: SDSpace.m) {
                if meals.isEmpty {
                    Text("등록된 급식 정보가 없어요")
                        .font(.sdSub)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.top, SDSpace.xs)
                } else {
                    ForEach(meals) { meal in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: SDSpace.s) {
                                Text(meal.displayTypeName)
                                    .font(.sdCaptionStrong)
                                    .foregroundStyle(isToday ? Color.sdPrimary : Color.sdSecondaryText)
                                if isToday && meal.id == meals.first?.id {
                                    SDTag(text: "오늘", foreground: .white, background: .sdHero)
                                }
                                Spacer(minLength: 0)
                                if let calories = meal.calories {
                                    Text(calories)
                                        .font(.sdCaption)
                                        .monospacedDigit()
                                        .foregroundStyle(Color.sdSubText)
                                }
                            }
                            Text(meal.dishes.map(\.name).joined(separator: ", "))
                                .font(.sdBody)
                                .foregroundStyle(Color.sdText)
                                .lineSpacing(3)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SDSpace.l)
        .padding(.vertical, SDSpace.l)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("이 날 급식 자세히 보기")
    }
}
