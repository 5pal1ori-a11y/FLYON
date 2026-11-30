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

    private var visibleDates: [Date] {
        app.mealMode == .daily ? [model.selectedDate] : model.weekDays
    }

    private var contextKey: String { "\(profile.school.id)|\(app.refreshToken)" }

    private var reloadKey: String {
        let months = Set(visibleDates.map(SDCalendar.monthKey)).sorted().joined(separator: ",")
        return "\(contextKey)|\(months)|\(retryCount)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.l) {
                    Picker("보기 방식", selection: Binding(get: { app.mealMode }, set: { app.mealMode = $0 })) {
                        ForEach(MealMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if model.isStale { SDNotice(kind: .stale) }
                    if model.isTruncated { SDNotice(kind: .truncated) }

                    switch app.mealMode {
                    case .daily: daily
                    case .weekly: weekly
                    }
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.bottom, SDSpace.xxl)
            }
            .background(Color.sdBackground)
            .navigationTitle("급식")
            .refreshable {
                await model.load(dates: visibleDates, school: profile.school, repository: app.repository, contextKey: contextKey, force: true)
            }
            .task(id: reloadKey) {
                await model.load(dates: visibleDates, school: profile.school, repository: app.repository, contextKey: contextKey, force: false)
            }
            .sensoryFeedback(.selection, trigger: model.selectedDate)
        }
    }

    // MARK: 일간

    @ViewBuilder
    private var daily: some View {
        SDPeriodBar(
            title: SDCalendar.string(model.selectedDate, "M월 d일 EEEE"),
            resetTitle: model.isToday ? nil : "오늘",
            onPrevious: { model.move(days: -1) },
            onNext: { model.move(days: 1) },
            onReset: { model.goToday() }
        )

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
                MealDetail(meal: meal, showsTypeName: meals.count == 1)
                ShareLink(item: shareText(for: meal)) {
                    Label("급식 공유하기", systemImage: "square.and.arrow.up")
                        .font(.sdBodyStrong)
                        .foregroundStyle(Color.sdPrimary)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.sdPrimarySoft, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
                }
            } else {
                SDCard {
                    SDStateMessage(systemImage: "fork.knife", title: "등록된 급식 정보가 없어요")
                }
            }
        }
    }

    private func shareText(for meal: Meal) -> String {
        let date = SDCalendar.date(fromYMD: meal.date).map { SDCalendar.string($0, "M월 d일 EEEE") } ?? meal.date
        var lines = ["\(profile.school.name) \(date) \(meal.displayTypeName)"]
        lines += meal.dishes.map { "· " + $0.name }
        if let calories = meal.calories { lines.append(calories) }
        return lines.joined(separator: "\n")
    }

    // MARK: 주간

    @ViewBuilder
    private var weekly: some View {
        SDPeriodBar(
            title: SDCalendar.weekTitle(startingAt: SDCalendar.startOfWeek(model.selectedDate)),
            resetTitle: model.isThisWeek ? nil : "이번 주",
            onPrevious: { model.move(days: -7) },
            onNext: { model.move(days: 7) },
            onReset: { model.goToday() }
        )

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
            ForEach(model.weekDays, id: \.self) { day in
                Button {
                    model.selectedDate = day
                    app.mealMode = .daily
                } label: {
                    WeeklyMealCard(day: day, meal: model.meal(on: day))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 하루 급식 상세

private struct MealDetail: View {
    let meal: Meal
    let showsTypeName: Bool
    @Environment(AppState.self) private var app

    var body: some View {
        SDCard {
            VStack(alignment: .leading, spacing: SDSpace.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(showsTypeName ? meal.displayTypeName : "메뉴")
                        .font(.sdCardTitle)
                        .foregroundStyle(Color.sdText)
                    Spacer()
                    if let calories = meal.calories {
                        Text(calories)
                            .font(.sdCaptionStrong)
                            .monospacedDigit()
                            .foregroundStyle(Color.sdSubText)
                    }
                }
                if meal.dishes.isEmpty {
                    Text("메뉴 정보가 없어요").font(.sdBody).foregroundStyle(Color.sdSubText)
                } else {
                    ForEach(meal.dishes) { dish in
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
                                .frame(minHeight: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Text("메뉴를 누르면 좋아하는 메뉴 · 싫어하는 메뉴로 표시할 수 있어요.")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                }
            }
        }

        if !meal.allergenCodes.isEmpty {
            SDCard {
                VStack(alignment: .leading, spacing: SDSpace.m) {
                    Text("알레르기 정보").font(.sdCardTitle).foregroundStyle(Color.sdText)
                    Text(
                        meal.allergenCodes
                            .map { "\($0) \(Allergen.name($0))" }
                            .joined(separator: "  ·  ")
                    )
                    .font(.sdBody)
                    .foregroundStyle(Color.sdText)
                    .fixedSize(horizontal: false, vertical: true)
                    Text("메뉴 옆 숫자는 알레르기 유발 식품 번호예요.")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                }
            }
        }

        if !meal.nutrients.isEmpty {
            FoldingCard(title: "영양 정보", lines: meal.nutrients)
        }
        if !meal.origins.isEmpty {
            FoldingCard(title: "원산지 정보", lines: meal.origins)
        }
    }
}

private struct FoldingCard: View {
    let title: String
    let lines: [String]
    @State private var isExpanded = false

    var body: some View {
        SDCard {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: SDSpace.s) {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .font(.sdCaption)
                            .foregroundStyle(Color.sdSubText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, SDSpace.m)
            } label: {
                Text(title).font(.sdCardTitle).foregroundStyle(Color.sdText)
            }
            .tint(Color.sdSubText)
        }
    }
}

private struct WeeklyMealCard: View {
    let day: Date
    let meal: Meal?

    private var isToday: Bool { SDCalendar.isSameDay(day, Date()) }

    var body: some View {
        SDCard {
            VStack(alignment: .leading, spacing: SDSpace.s) {
                HStack(alignment: .firstTextBaseline, spacing: SDSpace.s) {
                    Text(SDCalendar.string(day, "M월 d일 EEEE"))
                        .font(.sdCardTitle)
                        .foregroundStyle(isToday ? Color.sdPrimary : Color.sdText)
                    if isToday {
                        Text("오늘").font(.sdCaptionStrong).foregroundStyle(Color.sdPrimary)
                    }
                    Spacer()
                    if let calories = meal?.calories {
                        Text(calories).font(.sdCaption).monospacedDigit().foregroundStyle(Color.sdSubText)
                    }
                }
                if let meal, !meal.dishes.isEmpty {
                    Text(meal.dishes.map(\.name).joined(separator: "\n"))
                        .font(.sdBody)
                        .foregroundStyle(Color.sdText)
                        .lineSpacing(4)
                        .multilineTextAlignment(.leading)
                } else {
                    Text("등록된 급식 정보가 없어요")
                        .font(.sdBody)
                        .foregroundStyle(Color.sdSubText)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("이 날 급식 자세히 보기")
    }
}
