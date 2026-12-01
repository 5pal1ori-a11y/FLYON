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

    /// 월~일 7일. 주말에 급식이 나오는 학교(기숙사 등)도 있어 급식은 7일을 모두 보여준다.
    private var weekDates: [Date] { (0..<7).map { SDCalendar.addDays($0, to: weekStart) } }

    private var contextKey: String { "\(profile.school.id)|\(app.refreshToken)" }

    private var reloadKey: String {
        let months = Set(weekDates.map(SDCalendar.monthKey)).sorted().joined(separator: ",")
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
                    Picker("보기 방식", selection: Binding(get: { app.mealMode }, set: { app.mealMode = $0 })) {
                        ForEach(MealMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: SDSpace.s) {
                        SDPeriodBar(
                            title: weekTitle,
                            resetTitle: model.isToday ? nil : "오늘",
                            onPrevious: { model.move(days: -7) },
                            onNext: { model.move(days: 7) },
                            onReset: { model.goToday() }
                        )
                        if app.mealMode == .daily {
                            SDWeekStrip(
                                days: weekDates, selected: model.selectedDate,
                                marked: Set(weekDates.filter { model.meal(on: $0) != nil }.map(SDCalendar.ymd))
                            ) { model.selectedDate = $0 }
                        }
                    }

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
                        }
                    }
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.bottom, SDSpace.xxl)
            }
            .background(Color.sdBackground)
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
                await model.load(dates: weekDates, school: profile.school, repository: app.repository, contextKey: contextKey, force: true)
            }
            .task(id: reloadKey) {
                await model.load(dates: weekDates, school: profile.school, repository: app.repository, contextKey: contextKey, force: false)
            }
            .sensoryFeedback(.selection, trigger: model.selectedDate)
        }
    }

    private func shareText(for meal: Meal) -> String {
        let date = SDCalendar.date(fromYMD: meal.date).map { SDCalendar.string($0, "M월 d일 EEEE") } ?? meal.date
        var lines = ["\(profile.school.name) \(date) \(meal.displayTypeName)"]
        lines += meal.dishes.map { "· " + $0.name }
        if let calories = meal.calories { lines.append(calories) }
        return lines.joined(separator: "\n")
    }

    // MARK: 일간

    @ViewBuilder
    private var daily: some View {
        let meals = model.meals(on: model.selectedDate)
        if let meal = model.meal(on: model.selectedDate) {
            if meals.count > 1 {
                HStack(spacing: SDSpace.s) {
                    ForEach(meals) { item in
                        SDChip(title: item.displayTypeName, isSelected: item.id == meal.id) {
                            model.selectedType = item.typeCode
                        }
                    }
                }
            }
            MealMenu(meal: meal)
            MealFacts(meal: meal)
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
            Image(systemName: "fork.knife")
                .font(.title2)
                .foregroundStyle(Color.sdSubText)
                .frame(width: 64, height: 64)
                .background(Color.sdFill, in: Circle())
                .padding(.bottom, SDSpace.xs)
            Text("등록된 급식 정보가 없어요")
                .font(.sdCardTitle)
                .foregroundStyle(Color.sdText)
            Text(
                SDCalendar.string(model.selectedDate, "M월 d일 EEEE")
                    + (nearest == nil ? "\n이번 주에는 등록된 급식이 없어요." : "\n주말·공휴일이거나 아직 등록되지 않았을 수 있어요.")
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
        .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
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
                    WeeklyMealRow(day: day, meal: model.meal(on: day))
                }
                .buttonStyle(.plain)
                if index < days.count - 1 {
                    Rectangle().fill(Color.sdSeparator).frame(height: 1).padding(.leading, 72)
                }
            }
        }
        .padding(.vertical, SDSpace.xs)
        .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
    }
}

// MARK: - 메뉴 (가장 중요한 정보)

private struct MealMenu: View {
    let meal: Meal
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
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
                .padding(.bottom, SDSpace.s)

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
                            DishRow(dish: dish, mark: mark)
                                .padding(.vertical, SDSpace.m)
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < meal.dishes.count - 1 {
                            Rectangle().fill(Color.sdSeparator).frame(height: 1)
                        }
                    }
                }
            }
            .padding(.horizontal, SDSpace.l)
            .padding(.top, SDSpace.l)
            .padding(.bottom, SDSpace.s)
            .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))

            Text("음식 이름 아래 작은 글씨는 알레르기 유발 식품이에요. 메뉴를 누르면 좋아하는 메뉴 · 싫어하는 메뉴로 표시할 수 있어요.")
                .font(.sdCaption)
                .foregroundStyle(Color.sdSubText)
                .padding(.horizontal, SDSpace.xs)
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
                        Text(Allergen.name(code))
                            .font(.sdCaptionStrong)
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
            .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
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
    let meal: Meal?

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

            VStack(alignment: .leading, spacing: 6) {
                if let meal, !meal.dishes.isEmpty {
                    HStack(spacing: SDSpace.s) {
                        Text(meal.displayTypeName)
                            .font(.sdCaptionStrong)
                            .foregroundStyle(isToday ? Color.sdPrimary : Color.sdSecondaryText)
                        if isToday {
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
                } else {
                    Text("등록된 급식 정보가 없어요")
                        .font(.sdSub)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.top, SDSpace.xs)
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
