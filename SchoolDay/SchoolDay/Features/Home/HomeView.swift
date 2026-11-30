import SwiftUI

enum HomeRoute: Hashable {
    case schedule
    case schoolInfo
    case notifications
}

struct HomeView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = HomeViewModel()
    @State private var today = Date()
    @State private var retryCount = 0

    private var reloadKey: String {
        "\(profile.cacheKey)|\(app.refreshToken)|\(SDCalendar.ymd(today))|\(retryCount)"
    }

    var body: some View {
        NavigationStack(path: Binding(get: { app.homePath }, set: { app.homePath = $0 })) {
            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.l) {
                    header
                    if model.isStale { SDNotice(kind: .stale) }
                    if model.isTruncated { SDNotice(kind: .truncated) }
                    timetableCard
                    mealCard
                    scheduleCard
                    quickMenu
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.bottom, SDSpace.xxl)
            }
            .defaultScrollAnchor(DebugScreenshot.screen == "home-bottom" ? .bottom : .top)
            .background(Color.sdBackground)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await model.load(profile: profile, repository: app.repository, today: today, force: true)
            }
            .task(id: reloadKey) {
                await model.load(profile: profile, repository: app.repository, today: today, force: false)
            }
            .onChange(of: scenePhase) { _, phase in
                // 앱으로 돌아왔을 때 날짜가 바뀌었으면 오늘 정보를 다시 불러온다.
                if phase == .active { today = Date() }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .schedule: ScheduleView(profile: profile)
                case .schoolInfo: SchoolInfoView(school: profile.school)
                case .notifications: NotificationSettingsView()
                }
            }
        }
    }

    // MARK: 상단

    private var header: some View {
        HStack(alignment: .top, spacing: SDSpace.s) {
            VStack(alignment: .leading, spacing: SDSpace.xs) {
                Text(SDCalendar.string(today, "M월 d일 EEEE"))
                    .font(.sdCaptionStrong)
                    .foregroundStyle(Color.sdSubText)
                Text(greeting)
                    .font(.sdScreenTitle)
                    .foregroundStyle(Color.sdText)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(profile.school.name) · \(profile.classLabel)")
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            NavigationLink(value: HomeRoute.notifications) {
                Image(systemName: app.notificationSettings.isAnyEnabled ? "bell.fill" : "bell")
                    .font(.title3)
                    .foregroundStyle(Color.sdText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("알림 설정")
        }
        .padding(.top, SDSpace.l)
        .padding(.bottom, SDSpace.xs)
    }

    private var greeting: String {
        switch SDCalendar.minutesOfDay(today) / 60 {
        case 5..<11: return "좋은 아침이에요!"
        case 11..<13: return "오늘 급식은 확인했나요?"
        default: return "오늘도 즐거운 학교생활!"
        }
    }

    // MARK: ① 오늘의 시간표

    private var timetableCard: some View {
        SDCard {
            VStack(alignment: .leading, spacing: SDSpace.s) {
                SDCardHeader(
                    title: "오늘의 시간표",
                    subtitle: SDCalendar.string(today, "EEEE"),
                    actionTitle: "전체 보기",
                    action: { app.open(.timetable) }
                )
                switch model.timetable {
                case .loading:
                    SDLoading()
                case .failed(let message):
                    SDStateMessage(
                        systemImage: "exclamationmark.triangle", title: "시간표를 불러오지 못했어요",
                        message: message, retry: { retryCount += 1 }
                    )
                case .loaded(let weekEntries):
                    let entries = app.periods(on: today, weekEntries: weekEntries)
                    if entries.isEmpty {
                        SDStateMessage(
                            systemImage: "moon.zzz",
                            title: SDCalendar.isWeekend(today) ? "오늘은 수업이 없는 날이에요" : "등록된 시간표가 없어요"
                        )
                    } else {
                        TimelineView(.everyMinute) { context in
                            let statuses = PeriodRow.statuses(
                                for: entries, settings: app.periodSettings,
                                isToday: SDCalendar.isSameDay(context.date, today),
                                nowMinutes: SDCalendar.minutesOfDay(context.date)
                            )
                            VStack(spacing: 0) {
                                ForEach(entries) { entry in
                                    PeriodRow(
                                        item: entry,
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

    // MARK: ② 오늘의 급식

    private var mealCard: some View {
        SDCard {
            VStack(alignment: .leading, spacing: SDSpace.m) {
                SDCardHeader(
                    title: "오늘의 급식",
                    subtitle: todayMeal?.displayTypeName,
                    actionTitle: "자세히",
                    action: {
                        app.mealMode = .daily
                        app.open(.meal)
                    }
                )
                switch model.meals {
                case .loading:
                    SDLoading()
                case .failed(let message):
                    SDStateMessage(
                        systemImage: "exclamationmark.triangle", title: "급식을 불러오지 못했어요",
                        message: message, retry: { retryCount += 1 }
                    )
                case .loaded:
                    if let meal = todayMeal {
                        VStack(alignment: .leading, spacing: SDSpace.s) {
                            ForEach(meal.dishes) { DishRow(dish: $0, mark: app.mark(for: $0.name)) }
                        }
                        mealFacts(meal)
                    } else {
                        SDStateMessage(systemImage: "fork.knife", title: "등록된 급식 정보가 없어요")
                    }
                    Divider().overlay(Color.sdSeparator)
                    tomorrowPreview
                }
            }
        }
    }

    /// 점심을 우선 보여주고, 없으면 그날 첫 번째 식사를 보여준다.
    private func primaryMeal(on date: Date) -> Meal? {
        let list = model.meals.value?[SDCalendar.ymd(date)] ?? []
        return list.first { $0.typeCode == 2 } ?? list.first
    }

    private var todayMeal: Meal? { primaryMeal(on: today) }

    @ViewBuilder
    private func mealFacts(_ meal: Meal) -> some View {
        VStack(alignment: .leading, spacing: SDSpace.xs) {
            if let calories = meal.calories {
                Label(calories, systemImage: "flame")
            }
            if !meal.allergenCodes.isEmpty {
                Label(
                    "알레르기 " + meal.allergenCodes.map(Allergen.name).joined(separator: ", "),
                    systemImage: "exclamationmark.circle"
                )
            }
        }
        .font(.sdCaption)
        .foregroundStyle(Color.sdSubText)
        .labelStyle(.titleAndIcon)
    }

    private var tomorrowPreview: some View {
        let meal = primaryMeal(on: SDCalendar.addDays(1, to: today))
        return HStack(alignment: .firstTextBaseline, spacing: SDSpace.s) {
            Text("내일")
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdPrimary)
            Text(meal.map { $0.dishes.map(\.name).joined(separator: ", ") } ?? "등록된 급식 정보가 없어요")
                .font(.sdCaption)
                .foregroundStyle(Color.sdSubText)
                .lineLimit(2)
        }
    }

    // MARK: ③ 학교 일정

    private var scheduleCard: some View {
        SDCard {
            VStack(alignment: .leading, spacing: SDSpace.m) {
                NavigationLink(value: HomeRoute.schedule) {
                    HStack {
                        Text("학교 일정").font(.sdCardTitle).foregroundStyle(Color.sdText)
                        Spacer()
                        HStack(spacing: 2) {
                            Text("전체 보기")
                            Image(systemName: "chevron.right").imageScale(.small)
                        }
                        .font(.sdCaptionStrong)
                        .foregroundStyle(Color.sdSubText)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                switch model.events {
                case .loading:
                    SDLoading()
                case .failed(let message):
                    SDStateMessage(
                        systemImage: "exclamationmark.triangle", title: "일정을 불러오지 못했어요",
                        message: message, retry: { retryCount += 1 }
                    )
                case .loaded(let schoolEvents):
                    let ymd = SDCalendar.ymd(today)
                    let events = (schoolEvents + app.customEvents.filter { $0.date >= ymd })
                        .sorted { ($0.date, $0.name) < ($1.date, $1.name) }
                    if events.isEmpty {
                        SDStateMessage(systemImage: "calendar", title: "다가오는 일정이 없어요")
                    } else {
                        VStack(spacing: SDSpace.m) {
                            ForEach(events.prefix(4)) { event in
                                EventRow(event: event, today: today)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: ④ 빠른 메뉴

    private var quickMenu: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: SDSpace.m), GridItem(.flexible())], spacing: SDSpace.m) {
            Button {
                app.open(.timetable)
            } label: {
                QuickMenuLabel(title: "전체 시간표", systemImage: "calendar.day.timeline.left")
            }
            Button {
                app.mealMode = .weekly
                app.open(.meal)
            } label: {
                QuickMenuLabel(title: "주간 급식", systemImage: "fork.knife")
            }
            NavigationLink(value: HomeRoute.schedule) {
                QuickMenuLabel(title: "학사 일정", systemImage: "calendar")
            }
            NavigationLink(value: HomeRoute.schoolInfo) {
                QuickMenuLabel(title: "학교 정보", systemImage: "building.columns")
            }
        }
        .buttonStyle(.plain)
    }
}

private struct QuickMenuLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: SDSpace.m) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.sdPrimary)
                .frame(width: 24)
            Text(title)
                .font(.sdBodyStrong)
                .foregroundStyle(Color.sdText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SDSpace.l)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// 일정 한 줄 (홈 · 학사일정 공용)
struct EventRow: View {
    let event: SchoolEvent
    var today: Date? = nil

    private var dateText: String {
        guard let date = SDCalendar.date(fromYMD: event.date) else { return event.date }
        if let today, SDCalendar.isSameDay(date, today) { return "오늘" }
        return SDCalendar.string(date, "M.d (E)")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SDSpace.m) {
            Circle()
                .fill(event.kind.color)
                .frame(width: 8, height: 8)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.name)
                    .font(.sdBodyStrong)
                    .foregroundStyle(Color.sdText)
                    .fixedSize(horizontal: false, vertical: true)
                if !event.detail.isEmpty {
                    Text(event.detail)
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                }
            }
            Spacer(minLength: SDSpace.s)
            Text(dateText)
                .font(.sdCaption)
                .monospacedDigit()
                .foregroundStyle(Color.sdSubText)
        }
        .accessibilityElement(children: .combine)
    }
}
