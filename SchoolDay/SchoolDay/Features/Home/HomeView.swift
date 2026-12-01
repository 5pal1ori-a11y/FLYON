import SwiftUI

enum HomeRoute: Hashable {
    case schedule
    case schoolInfo
    case notifications
}

/// 홈. 위에서부터 중요한 순서로 놓는다.
/// ① 지금 수업(가장 크게) → ② 오늘 시간표 흐름 → ③ 급식 → ④ 다가오는 일정 → ⑤ 바로가기
struct HomeView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @Environment(CommunityStore.self) private var community
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = HomeViewModel()
    @State private var hotPosts: [CommunityPost] = []
    @State private var today = Date()
    @State private var retryCount = 0

    private var reloadKey: String {
        "\(profile.cacheKey)|\(app.refreshToken)|\(SDCalendar.ymd(today))|\(retryCount)"
    }

    var body: some View {
        NavigationStack(path: Binding(get: { app.homePath }, set: { app.homePath = $0 })) {
            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.xxl) {
                    VStack(alignment: .leading, spacing: SDSpace.l) {
                        header
                        if model.isStale { SDNotice(kind: .stale) }
                        if model.isTruncated { SDNotice(kind: .truncated) }
                        timetableSection
                        glance
                    }
                    mealSection
                    scheduleSection
                    if CommunityAPI.isConfigured { communitySection }
                    shortcuts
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
            .task(id: "\(community.session ?? "")|\(SDCalendar.ymd(today))") {
                await loadHotPosts()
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
        VStack(alignment: .leading, spacing: SDSpace.m) {
            // 브랜드 줄: 로고 + 이름, 오른쪽에 알림
            HStack(spacing: SDSpace.s) {
                Image("BrandIcon")
                    .resizable()
                    .frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.sdCardBorder, lineWidth: 1))
                    .accessibilityHidden(true)
                Text("스쿨데이")
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .foregroundStyle(Color.sdPrimary)
                Spacer(minLength: 0)
                NavigationLink(value: HomeRoute.notifications) {
                    Image(systemName: app.notificationSettings.isAnyEnabled ? "bell.fill" : "bell")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.sdText)
                        .frame(width: 40, height: 40)
                        .background(Color.sdFill, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("알림 설정")
            }

            // 학교 띠: 옅은 블루 면에 학교와 학년·반
            NavigationLink(value: HomeRoute.schoolInfo) {
                HStack(spacing: SDSpace.s) {
                    Image(systemName: "building.columns.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.sdPrimary)
                    Text(profile.school.name)
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdText)
                        .lineLimit(1)
                    Spacer(minLength: SDSpace.s)
                    Text(profile.classLabel)
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.sdPrimary.opacity(0.6))
                }
                .padding(.horizontal, SDSpace.l)
                .frame(minHeight: 48)
                .background(Color.sdPrimarySoft, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(profile.school.name) \(profile.classLabel), 학교 정보")

            VStack(alignment: .leading, spacing: 2) {
                Text(SDCalendar.string(today, "M월 d일 EEEE"))
                    .font(.sdSubStrong)
                    .foregroundStyle(Color.sdSubText)
                Text(greeting)
                    .font(.sdScreenTitle)
                    .foregroundStyle(Color.sdText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, SDSpace.xs)
            .accessibilityElement(children: .combine)
        }
        .padding(.top, SDSpace.xs)
    }

    private var greeting: String {
        switch SDCalendar.minutesOfDay(DebugScreenshot.now(today)) / 60 {
        case 5..<11: return "좋은 아침이에요!"
        case 11..<13: return "오늘 급식은 확인했나요?"
        default: return "오늘도 즐거운 학교생활!"
        }
    }

    // MARK: ① 지금 수업 + ② 오늘 시간표 흐름

    @ViewBuilder
    private var timetableSection: some View {
        switch model.timetable {
        case .loading:
            SDCard { SDLoading() }
        case .failed(let message):
            SDCard {
                SDStateMessage(
                    systemImage: "exclamationmark.triangle", title: "시간표를 불러오지 못했어요",
                    message: message, retry: { retryCount += 1 }
                )
            }
        case .loaded(let weekEntries):
            let periods = app.periods(on: today, weekEntries: weekEntries)
            TimelineView(.everyMinute) { context in
                let clock = DebugScreenshot.now(context.date)
                let isToday = SDCalendar.isSameDay(clock, today)
                let now = SDCalendar.minutesOfDay(clock)
                VStack(alignment: .leading, spacing: SDSpace.m) {
                    Button {
                        app.open(.timetable)
                    } label: {
                        NowBlock(
                            moment: isToday
                                ? ClassMoment.resolve(periods: periods, settings: app.periodSettings, nowMinutes: now)
                                : (periods.isEmpty ? .noClass : .finished(lastPeriod: periods.last?.period ?? 0)),
                            settings: app.periodSettings,
                            isWeekend: SDCalendar.isWeekend(today)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("시간표 전체 보기")

                    if !periods.isEmpty {
                        TodayStrip(
                            periods: periods,
                            statuses: PeriodStatus.map(
                                for: periods, settings: app.periodSettings, isToday: isToday, nowMinutes: now
                            ),
                            settings: app.periodSettings
                        )
                    }
                }
            }
        }
    }

    // MARK: 오늘 한눈에 (수업 · 급식 · 일정 요약)

    private var glance: some View {
        let periods = app.periods(on: today, weekEntries: model.timetable.value ?? [])
        let lastEnd = periods.map { app.periodSettings.range(for: $0.period).end }.max()
        let meal = todayMeal
        let kcal = meal?.calories?.split(separator: " ").first.flatMap { Double($0) }
        let ymd = SDCalendar.ymd(today)
        let next = EventGroup.make(from: (model.events.value ?? []) + app.customEvents).first { $0.endDate >= ymd }

        return HStack(spacing: SDSpace.s) {
            Button {
                app.open(.timetable)
            } label: {
                GlanceTile(
                    tone: SubjectColor.palette[0], label: "오늘 수업",
                    value: periods.isEmpty ? "없음" : "\(periods.count)교시",
                    caption: lastEnd.map { "\(PeriodSettings.clock($0)) 끝" } ?? "쉬는 날"
                )
            }
            Button {
                app.mealMode = .daily
                app.open(.meal)
            } label: {
                GlanceTile(
                    tone: SubjectColor.palette[2], label: "급식",
                    value: kcal.map { "\(Int($0.rounded()))" } ?? (meal == nil ? "없음" : meal?.displayTypeName ?? ""),
                    caption: kcal == nil ? (meal == nil ? "등록 전" : "칼로리 정보 없음") : "kcal · \(meal?.displayTypeName ?? "")"
                )
            }
            NavigationLink(value: HomeRoute.schedule) {
                GlanceTile(
                    tone: SubjectColor.palette[3], label: "다음 일정",
                    value: next.map { Self.ddayText($0, today: today) } ?? "없음",
                    caption: next?.first.name ?? "이번 달 일정 없음"
                )
            }
        }
        .buttonStyle(.plain)
    }

    private static func ddayText(_ group: EventGroup, today: Date) -> String {
        guard let start = SDCalendar.date(fromYMD: group.first.date) else { return "-" }
        let days = SDCalendar.calendar.dateComponents([.day], from: SDCalendar.startOfDay(today), to: start).day ?? 0
        return days <= 0 ? "오늘" : "D-\(days)"
    }

    // MARK: ③ 오늘의 급식

    private var mealSection: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            SDSectionHeader(
                title: "오늘의 급식",
                detail: todayMeal.map { [$0.displayTypeName, $0.calories].compactMap { $0 }.joined(separator: " · ") }
            ) {
                Button {
                    app.mealMode = .daily
                    app.open(.meal)
                } label: {
                    SDMoreLabel(title: "자세히")
                }
                .buttonStyle(.plain)
            }

            switch model.meals {
            case .loading:
                SDCard { SDLoading() }
            case .failed(let message):
                SDCard {
                    SDStateMessage(
                        systemImage: "exclamationmark.triangle", title: "급식을 불러오지 못했어요",
                        message: message, retry: { retryCount += 1 }
                    )
                }
            case .loaded:
                VStack(spacing: 0) {
                    if let meal = todayMeal {
                        mealSummary(meal)
                    } else {
                        SDStateMessage(systemImage: "fork.knife", title: "등록된 급식 정보가 없어요")
                            .padding(SDSpace.l)
                    }
                    tomorrowPreview
                }
                .sdCard()
            }
        }
    }

    /// 점심을 우선 보여주고, 없으면 그날 첫 번째 식사를 보여준다.
    private func primaryMeal(on date: Date) -> Meal? {
        let list = model.meals.value?[SDCalendar.ymd(date)] ?? []
        return list.first { $0.typeCode == 2 } ?? list.first
    }

    private var todayMeal: Meal? { primaryMeal(on: today) }

    private func mealSummary(_ meal: Meal) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 메뉴는 두 줄로 나눠 한눈에 들어오게 한다.
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: SDSpace.l, alignment: .topLeading),
                          GridItem(.flexible(), alignment: .topLeading)],
                alignment: .leading, spacing: SDSpace.m
            ) {
                ForEach(meal.dishes) { dish in
                    DishRow(dish: dish, mark: app.mark(for: dish.name), allergens: .hidden)
                }
            }
            .padding(SDSpace.l)

            if !meal.allergenCodes.isEmpty {
                SDMenuDivider(inset: SDSpace.l)
                HStack(alignment: .firstTextBaseline, spacing: SDSpace.m) {
                    Text("알레르기")
                        .font(.sdCaptionStrong)
                        .foregroundStyle(Color.sdSecondaryText)
                    Text(meal.allergenCodes.map(Allergen.name).joined(separator: ", "))
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, SDSpace.l)
                .padding(.vertical, SDSpace.m)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tomorrowPreview: some View {
        let meal = primaryMeal(on: SDCalendar.addDays(1, to: today))
        return HStack(alignment: .firstTextBaseline, spacing: SDSpace.m) {
            Text("내일")
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdSecondaryText)
            Text(meal.map { $0.dishes.map(\.name).joined(separator: ", ") } ?? "등록된 급식 정보가 없어요")
                .font(.sdCaption)
                .foregroundStyle(Color.sdSubText)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SDSpace.l)
        .padding(.vertical, SDSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sdFill.opacity(0.6))
        .clipShape(
            UnevenRoundedRectangle(
                bottomLeadingRadius: SDRadius.card, bottomTrailingRadius: SDRadius.card, style: .continuous
            )
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: ④ 다가오는 일정

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            SDSectionHeader(title: "다가오는 일정") {
                NavigationLink(value: HomeRoute.schedule) {
                    SDMoreLabel(title: "전체 보기")
                }
                .buttonStyle(.plain)
            }

            switch model.events {
            case .loading:
                SDCard { SDLoading() }
            case .failed(let message):
                SDCard {
                    SDStateMessage(
                        systemImage: "exclamationmark.triangle", title: "일정을 불러오지 못했어요",
                        message: message, retry: { retryCount += 1 }
                    )
                }
            case .loaded(let schoolEvents):
                let ymd = SDCalendar.ymd(today)
                let groups = EventGroup.make(from: schoolEvents + app.customEvents)
                    .filter { $0.endDate >= ymd }
                if groups.isEmpty {
                    SDCard { SDStateMessage(systemImage: "calendar", title: "다가오는 일정이 없어요") }
                } else {
                    EventGroupList(groups: Array(groups.prefix(3)), today: today)
                }
            }
        }
    }

    // MARK: 커뮤니티 (가입했으면 인기 글, 아니면 소개)

    private var communitySection: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            SDSectionHeader(title: "커뮤니티", detail: hotPosts.isEmpty ? nil : "이번 주 인기 글") {
                Button {
                    app.open(.community)
                } label: {
                    SDMoreLabel(title: "더 보기")
                }
                .buttonStyle(.plain)
            }

            if hotPosts.isEmpty {
                Button {
                    app.open(.community)
                } label: {
                    HStack(spacing: SDSpace.m) {
                        SDIconTile(systemImage: "bubble.left.and.bubble.right", size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(community.isJoined ? "아직 인기 글이 없어요" : "전국 친구들과 이야기해 보세요")
                                .font(.sdBodyStrong)
                                .foregroundStyle(Color.sdText)
                            Text(community.isJoined ? "첫 글을 남겨 보세요." : "학교생활, 공부·시험, 동아리 이야기를 나눠요.")
                                .font(.sdCaption)
                                .foregroundStyle(Color.sdSubText)
                        }
                        Spacer(minLength: SDSpace.s)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.sdSubText.opacity(0.6))
                    }
                    .padding(SDSpace.l)
                    .sdCard()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(hotPosts.enumerated()), id: \.element.id) { index, post in
                        Button {
                            app.open(.community)
                        } label: {
                            HStack(spacing: SDSpace.m) {
                                Text("\(index + 1)")
                                    .font(.sdNumber)
                                    .foregroundStyle(Color.sdPrimary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(post.title)
                                        .font(.sdBodyStrong)
                                        .foregroundStyle(Color.sdText)
                                        .lineLimit(1)
                                    Text("\(CommunityChannel.title(for: post.channel)) · 추천 \(post.like_count) · 댓글 \(post.comment_count)")
                                        .font(.sdCaption)
                                        .monospacedDigit()
                                        .foregroundStyle(Color.sdSubText)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, SDSpace.m)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < hotPosts.count - 1 { SDMenuDivider(inset: 30) }
                    }
                }
                .padding(.horizontal, SDSpace.l)
                .padding(.vertical, SDSpace.xs)
                .sdCard()
            }
        }
    }

    private func loadHotPosts() async {
        if DebugScreenshot.screen != nil, !community.isJoined {
            hotPosts = Array(DebugScreenshot.samplePosts.prefix(3))
            return
        }
        guard CommunityAPI.isConfigured, let token = community.session else {
            hotPosts = []
            return
        }
        do {
            let response: PostsResponse = try await CommunityAPI.request(
                "GET", "/posts", query: ["scope": "all", "sort": "popular"], token: token
            )
            hotPosts = Array(response.posts.prefix(3))
        } catch {
            community.handle(error)
        }
    }

    // MARK: ⑤ 바로가기

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            SDSectionHeader(title: "바로가기")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: SDSpace.m), GridItem(.flexible())], spacing: SDSpace.m) {
                Button {
                    app.open(.timetable)
                } label: {
                    ShortcutCard(title: "전체 시간표", caption: "이번 주 수업 한눈에", systemImage: "calendar.day.timeline.left")
                }
                Button {
                    app.mealMode = .weekly
                    app.open(.meal)
                } label: {
                    ShortcutCard(title: "주간 급식", caption: "일주일 메뉴 미리 보기", systemImage: "fork.knife")
                }
                NavigationLink(value: HomeRoute.schedule) {
                    ShortcutCard(title: "학사 일정", caption: "시험 · 방학 · 행사", systemImage: "calendar")
                }
                NavigationLink(value: HomeRoute.schoolInfo) {
                    ShortcutCard(title: "학교 정보", caption: "주소 · 연락처", systemImage: "building.columns")
                }
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - 지금 수업 블록

/// 홈에서 가장 크게 보여주는 블록. 수업 중이거나 다음 수업이 있으면 블루 면, 아니면 흰 면.
private struct NowBlock: View {
    let moment: ClassMoment
    let settings: PeriodSettings
    let isWeekend: Bool

    var body: some View {
        switch moment {
        case .inClass(let current, let minutesLeft, let progress, let next):
            let range = settings.range(for: current.period)
            filled {
                headline(
                    eyebrow: "지금 \(current.period)교시", title: current.subject,
                    number: ClassMoment.durationText(minutesLeft), unit: "남음"
                )
                VStack(spacing: 6) {
                    ProgressView(value: min(max(progress, 0), 1))
                        .tint(.white)
                        .background(Color.white.opacity(0.28), in: Capsule())
                        .accessibilityLabel("수업 진행")
                    HStack {
                        Text(PeriodSettings.clock(range.start))
                        Spacer()
                        Text(PeriodSettings.clock(range.end))
                    }
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
                }
                if let next {
                    footer(
                        label: "다음", text: "\(next.period)교시 \(next.subject)",
                        trailing: PeriodSettings.clock(settings.range(for: next.period).start)
                    )
                } else {
                    footer(label: "안내", text: "오늘 마지막 수업이에요", trailing: nil)
                }
            }
        case .upcoming(let next, let minutesUntil, let isFirst):
            filled {
                headline(
                    eyebrow: isFirst ? "첫 수업 · \(next.period)교시" : "다음 수업 · \(next.period)교시",
                    title: next.subject,
                    number: ClassMoment.durationText(minutesUntil), unit: "뒤"
                )
                footer(
                    label: "시간", text: settings.label(for: next.period),
                    trailing: next.memo.isEmpty ? nil : next.memo
                )
            }
        case .finished(let lastPeriod):
            plain(
                systemImage: "checkmark.circle.fill",
                title: "오늘 수업을 모두 마쳤어요",
                message: "\(lastPeriod)교시까지 수고했어요."
            )
        case .noClass:
            plain(
                systemImage: "moon.zzz.fill",
                title: isWeekend ? "오늘은 수업이 없는 날이에요" : "등록된 시간표가 없어요",
                message: isWeekend ? "푹 쉬고 월요일에 만나요." : "시간표 탭에서 직접 입력할 수 있어요."
            )
        }
    }

    private func filled<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SDSpace.l) { content() }
            .padding(SDSpace.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.sdHero, in: RoundedRectangle(cornerRadius: SDRadius.hero, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    /// 왼쪽에 교시·과목, 오른쪽에 남은 시간. 과목명과 숫자의 글자 밑선을 맞춘다.
    private func headline(eyebrow: String, title: String, number: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: SDSpace.xs) {
            Text(eyebrow)
                .font(.sdCaptionStrong)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, SDSpace.xs)
                .background(Color.white.opacity(0.2), in: Capsule())
                .padding(.bottom, SDSpace.xs)
            HStack(alignment: .firstTextBaseline, spacing: SDSpace.m) {
                Text(title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: SDSpace.s)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(number)
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                    Text(unit)
                        .font(.sdSubStrong)
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
            }
        }
    }

    private func footer(label: String, text: String, trailing: String?) -> some View {
        HStack(spacing: SDSpace.s) {
            Text(label)
                .font(.sdMicro)
                .foregroundStyle(.white)
                .padding(.horizontal, SDSpace.s)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.2), in: Capsule())
            Text(text)
                .font(.sdSubStrong)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: SDSpace.s)
            if let trailing {
                Text(trailing)
                    .font(.sdSub)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
        }
        .padding(.top, SDSpace.m)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1)
        }
    }

    private func plain(systemImage: String, title: String, message: String) -> some View {
        HStack(spacing: SDSpace.l) {
            SDIconTile(systemImage: systemImage, size: 52, shape: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.sdCardTitle).foregroundStyle(Color.sdText)
                Text(message).font(.sdCaption).foregroundStyle(Color.sdSubText)
            }
            Spacer(minLength: 0)
        }
        .padding(SDSpace.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sdCard(radius: SDRadius.hero)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 오늘 시간표 흐름

/// 오늘 수업을 가로로 훑어보는 띠. 과목 색은 시간표 탭과 같은 규칙을 쓴다.
private struct TodayStrip: View {
    let periods: [DisplayPeriod]
    let statuses: [Int: PeriodStatus]
    let settings: PeriodSettings

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SDSpace.s) {
                    ForEach(periods) { item in
                        tile(item, status: statuses[item.period] ?? .normal)
                            .id(item.period)
                    }
                }
                .padding(.horizontal, SDSpace.xl)
            }
            .padding(.horizontal, -SDSpace.xl)
            .onAppear {
                // 지금 또는 다음 수업이 보이는 위치에서 시작한다.
                let focus = periods.first { item in
                    let status = statuses[item.period] ?? .normal
                    return status == .current || status == .next
                }
                if let focus {
                    proxy.scrollTo(focus.period, anchor: .center)
                }
            }
        }
    }

    private func tile(_ item: DisplayPeriod, status: PeriodStatus) -> some View {
        let tone = SubjectColor.tone(index: item.colorIndex, subject: item.subject)
        let isCurrent = status == .current
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: SDSpace.xs) {
                Text("\(item.period)교시")
                    .font(.sdMicro)
                    .foregroundStyle(isCurrent ? Color.white : (status == .done ? Color.sdSubText : tone.ink))
                Spacer(minLength: 0)
                Text(PeriodSettings.clock(settings.range(for: item.period).start))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(isCurrent ? Color.white.opacity(0.85) : Color.sdSecondaryText)
            }
            Text(item.subject)
                .font(.sdSubStrong)
                .foregroundStyle(isCurrent ? Color.white : (status == .done ? Color.sdSubText : Color.sdText))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(SDSpace.m)
        .frame(width: 112, height: 76, alignment: .topLeading)
        .background(
            isCurrent ? Color.sdHero : (status == .done ? Color.sdFill : tone.fill),
            in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityValue(isCurrent ? "수업 중" : (status == .done ? "끝남" : ""))
    }
}

// MARK: - 오늘 한눈에 타일

private struct GlanceTile: View {
    let tone: SDTone
    let label: String
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.sdMicro)
                .foregroundStyle(tone.ink)
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Color.sdText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(Color.sdSecondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(SDSpace.m)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
        .background(tone.fill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 바로가기

private struct ShortcutCard: View {
    let title: String
    let caption: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                Text(title)
                    .font(.sdBodyStrong)
                    .foregroundStyle(Color.sdText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.sdSubText)
            }
            Text(caption)
                .font(.sdCaption)
                .foregroundStyle(Color.sdSubText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack {
                Spacer()
                SDIconTile(systemImage: systemImage, size: 44)
            }
            .padding(.top, SDSpace.s)
        }
        .padding(SDSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sdCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
