import SwiftUI

enum HomeRoute: Hashable {
    case schedule
    case schoolInfo
    case notifications
}

/// 홈: 학교생활 대시보드.
/// 상단(학교·날짜) → 지금 수업(블루, 가장 크게) → 오늘의 시간표 → 오늘의 급식 → 다가오는 일정
/// → 커뮤니티 최신 글 → 급식 이야기 → 바로가기. 섹션은 접어 둘 수 있고 그 상태를 기억한다.
struct HomeView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @Environment(CommunityStore.self) private var community
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = HomeViewModel()
    @State private var latestPosts: [CommunityPost] = []
    @State private var mealPosts: [CommunityPost] = []
    @State private var today = Date()
    @State private var retryCount = 0

    /// 섹션 순서. 나중에 사용자가 순서를 바꿀 수 있도록 한곳에 모아 둔다.
    private enum Section: String, CaseIterable {
        case timetable, meal, schedule, community, mealTalk, shortcuts
    }
    private let order: [Section] = Section.allCases

    private var reloadKey: String {
        "\(profile.cacheKey)|\(app.refreshToken)|\(SDCalendar.ymd(today))|\(retryCount)"
    }

    var body: some View {
        NavigationStack(path: Binding(get: { app.homePath }, set: { app.homePath = $0 })) {
            ScrollView {
                // 흰 화면 위에 섹션을 그대로 놓고, 섹션 사이는 굵은 회색 띠로 나눈다. (카드를 쌓지 않는다)
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(.bottom, SDSpace.l)
                    shortcuts
                        .padding(.bottom, SDSpace.l)
                    nowSection
                    if model.isStale { SDNotice(kind: .stale).padding(.top, SDSpace.m) }
                    if model.isTruncated { SDNotice(kind: .truncated).padding(.top, SDSpace.m) }
                    ForEach(order.filter { $0 != .shortcuts }, id: \.self) { section in
                        sectionView(section)
                    }
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.bottom, SDSpace.xxl)
            }
            .defaultScrollAnchor(DebugScreenshot.screen == "home-bottom" ? .bottom : .top)
            .background(Color.sdBackground)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await model.load(profile: profile, repository: app.repository, today: today, force: true)
                await loadPosts()
            }
            .task(id: reloadKey) {
                await model.load(profile: profile, repository: app.repository, today: today, force: false)
            }
            .task(id: "\(community.session ?? "")|\(SDCalendar.ymd(today))") {
                await loadPosts()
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

    @ViewBuilder
    private func sectionView(_ section: Section) -> some View {
        let content = sectionContent(section)
        if isVisible(section) {
            VStack(alignment: .leading, spacing: 0) {
                SDBand().padding(.top, SDSpace.xl)
                content.padding(.top, SDSpace.l)
            }
        }
    }

    /// 데이터가 없어 통째로 숨기는 섹션 (빈 띠가 남지 않게)
    private func isVisible(_ section: Section) -> Bool {
        switch section {
        case .timetable:
            if case .loaded(let entries) = model.timetable { return !app.periods(on: today, weekEntries: entries).isEmpty }
            return false
        case .community: return CommunityAPI.isConfigured || DebugScreenshot.screen != nil
        case .mealTalk: return (CommunityAPI.isConfigured && community.isJoined) || DebugScreenshot.screen != nil
        default: return true
        }
    }

    @ViewBuilder
    private func sectionContent(_ section: Section) -> some View {
        switch section {
        case .timetable: todayTimetable
        case .meal: mealSection
        case .schedule: scheduleSection
        case .community: communitySection
        case .mealTalk: mealTalkSection
        case .shortcuts: shortcuts
        }
    }

    // MARK: 상단: 날짜 · 학교 · 학년반, 알림 · 내 정보

    private var header: some View {
        HStack(alignment: .center, spacing: SDSpace.s) {
            NavigationLink(value: HomeRoute.schoolInfo) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(SDCalendar.string(today, "M월 d일 EEEE"))
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdSubText)
                    HStack(spacing: SDSpace.s) {
                        Text(profile.school.name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Color.sdText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(profile.classLabel)
                            .font(.sdCaptionStrong)
                            .foregroundStyle(Color.sdPrimary)
                            .padding(.horizontal, SDSpace.s)
                            .padding(.vertical, 3)
                            .background(Color.sdPrimarySoft, in: Capsule())
                            .fixedSize()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(profile.school.name) \(profile.classLabel), 학교 정보")

            Spacer(minLength: SDSpace.s)

            NavigationLink(value: HomeRoute.notifications) {
                Image(systemName: app.notificationSettings.isAnyEnabled ? "bell.fill" : "bell")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.sdText)
                    .frame(width: 40, height: 40)
                    .background(Color.sdSurface, in: Circle())
                    .overlay(Circle().strokeBorder(Color.sdCardBorder, lineWidth: 1))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("알림 설정")

            Button {
                app.open(.my)
            } label: {
                Text("\(profile.grade)-\(profile.classNumber)")
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 2)
                    .frame(width: 40, height: 40)
                    .background(Color.sdHero, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("내 정보")
        }
        .padding(.top, SDSpace.s)
    }

    // MARK: 공통 섹션 머리줄 (접기 · 펼치기 + 전체 보기)

    private func sectionHeader(_ id: Section, title: String, detail: String? = nil,
                               more: String? = nil, moreLabel: String? = nil, action: (() -> Void)? = nil) -> some View {
        let isCollapsed = app.collapsedHomeSections.contains(id.rawValue)
        return HStack(spacing: SDSpace.s) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { app.toggleHomeSection(id.rawValue) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: SDSpace.s) {
                    Text(title).font(.system(size: 19, weight: .bold)).foregroundStyle(Color.sdText)
                    if let detail {
                        Text(detail).font(.sdCaption).foregroundStyle(Color.sdSubText).lineLimit(1)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.sdSubText)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isCollapsed ? "접힘" : "펼침")
            .accessibilityHint("눌러서 접거나 펼치기")
            Spacer(minLength: SDSpace.s)
            if let more, let action {
                Button(action: action) { SDMoreLabel(title: more) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(moreLabel ?? more)
            }
        }
    }

    private func isOpen(_ id: Section) -> Bool { !app.collapsedHomeSections.contains(id.rawValue) }

    // MARK: 지금 수업 (블루 카드)

    @ViewBuilder
    private var nowSection: some View {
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
            let tomorrow = SDCalendar.addDays(1, to: today)
            let tomorrowFirst = app.periods(on: tomorrow, weekEntries: weekEntries).first
            TimelineView(.everyMinute) { context in
                let clock = DebugScreenshot.now(context.date)
                let isToday = SDCalendar.isSameDay(clock, today)
                Button {
                    app.open(.timetable)
                } label: {
                    NowBlock(
                        moment: isToday
                            ? ClassMoment.resolve(periods: periods, settings: app.periodSettings, nowMinutes: SDCalendar.minutesOfDay(clock))
                            : (periods.isEmpty ? .noClass : .finished(lastPeriod: periods.last?.period ?? 0)),
                        settings: app.periodSettings,
                        isWeekend: SDCalendar.isWeekend(today),
                        tomorrowFirst: tomorrowFirst
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint("시간표 전체 보기")
            }
        }
    }

    // MARK: 오늘의 시간표 (리스트로 요약)

    @ViewBuilder
    private var todayTimetable: some View {
        if case .loaded(let weekEntries) = model.timetable {
            let periods = app.periods(on: today, weekEntries: weekEntries)
            if !periods.isEmpty {
                VStack(alignment: .leading, spacing: SDSpace.s) {
                    sectionHeader(.timetable, title: "오늘의 시간표", detail: "\(periods.count)교시",
                                  more: "전체 보기", moreLabel: "시간표 전체 보기") { app.open(.timetable) }
                    if isOpen(.timetable) {
                        TimelineView(.everyMinute) { context in
                            let clock = DebugScreenshot.now(context.date)
                            let statuses = PeriodStatus.map(
                                for: periods, settings: app.periodSettings,
                                isToday: SDCalendar.isSameDay(clock, today), nowMinutes: SDCalendar.minutesOfDay(clock)
                            )
                            TodayList(periods: periods, statuses: statuses, settings: app.periodSettings) {
                                app.open(.timetable)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 오늘의 급식 (점심 · 저녁)

    private var mealSection: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            sectionHeader(.meal, title: "오늘의 급식", detail: todayMeals.first?.calories,
                          more: "전체 보기", moreLabel: "급식 전체 보기") {
                app.mealMode = .daily
                app.open(.meal)
            }
            if isOpen(.meal) {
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
                        if todayMeals.isEmpty {
                            SDStateMessage(systemImage: "fork.knife", title: "오늘은 등록된 급식이 없어요")
                                .padding(SDSpace.l)
                        } else {
                            ForEach(Array(todayMeals.enumerated()), id: \.element.id) { index, meal in
                                HomeMealBlock(meal: meal)
                                if index < todayMeals.count - 1 { SDMenuDivider(inset: 0) }
                            }
                        }
                        tomorrowPreview
                    }
                }
            }
        }
    }

    /// 오늘의 점심 · 저녁 (아침이 있으면 아침은 뺀다: 등교 전이라 홈에서는 덜 중요하다)
    private var todayMeals: [Meal] {
        let list = model.meals.value?[SDCalendar.ymd(today)] ?? []
        let main = list.filter { $0.typeCode != 1 }
        return (main.isEmpty ? list : main).sorted { $0.typeCode < $1.typeCode }
    }

    private var tomorrowPreview: some View {
        let list = model.meals.value?[SDCalendar.ymd(SDCalendar.addDays(1, to: today))] ?? []
        let meal = list.first { $0.typeCode == 2 } ?? list.first
        return HStack(alignment: .firstTextBaseline, spacing: SDSpace.m) {
            Text("내일")
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdPrimary)
                .padding(.horizontal, SDSpace.s)
                .padding(.vertical, 3)
                .background(Color.sdPrimarySoft, in: Capsule())
            Text(meal.map { $0.dishes.map(\.name).joined(separator: ", ") } ?? "등록된 급식 정보가 없어요")
                .font(.sdSub)
                .foregroundStyle(Color.sdSecondaryText)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.top, SDSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: 다가오는 일정

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            sectionHeader(.schedule, title: "다가오는 일정", more: "전체 보기", moreLabel: "학사 일정 전체 보기") {
                app.homePath = [.schedule]
            }
            if isOpen(.schedule) {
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
                    let groups = EventGroup.make(from: schoolEvents + app.customEvents).filter { $0.endDate >= ymd }
                    if groups.isEmpty {
                        SDCard { SDStateMessage(systemImage: "calendar", title: "다가오는 일정이 없어요") }
                    } else {
                        EventGroupList(groups: Array(groups.prefix(3)), today: today, flat: true)
                    }
                }
            }
        }
    }

    // MARK: 커뮤니티 최신 글 · 급식 이야기

    private var communitySection: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            sectionHeader(.community, title: "커뮤니티", detail: latestPosts.isEmpty ? nil : "최신 글",
                          more: "더 보기", moreLabel: "커뮤니티 더 보기") { app.openCommunity(channel: nil) }
            if isOpen(.community) {
                if latestPosts.isEmpty {
                    Button {
                        app.openCommunity(channel: nil)
                    } label: {
                        HStack(spacing: SDSpace.m) {
                            SDIconTile(systemImage: "bubble.left.and.bubble.right", size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(community.isJoined ? "아직 글이 없어요" : "전국 친구들과 이야기해 보세요")
                                    .font(.sdBodyStrong)
                                    .foregroundStyle(Color.sdText)
                                Text(community.isJoined ? "첫 글을 남겨 보세요." : "학교생활, 공부·시험, 급식 이야기를 나눠요.")
                                    .font(.sdCaption)
                                    .foregroundStyle(Color.sdSubText)
                            }
                            Spacer(minLength: SDSpace.s)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.sdSubText.opacity(0.6))
                        }
                        .padding(SDSpace.l)
                        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    PostSummaryList(posts: latestPosts) { app.openCommunity(channel: nil) }
                }
            }
        }
    }

    private var mealTalkSection: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            sectionHeader(.mealTalk, title: "급식 이야기", detail: "오늘 급식 어땠나요?",
                          more: "더 보기", moreLabel: "급식 이야기 더 보기") { app.openCommunity(channel: "meal") }
            if isOpen(.mealTalk) {
                if mealPosts.isEmpty {
                    Button {
                        app.openCommunity(channel: "meal")
                    } label: {
                        HStack(spacing: SDSpace.m) {
                            SDIconTile(systemImage: "fork.knife", size: 44)
                            Text("오늘 급식 이야기를 처음으로 남겨 보세요")
                                .font(.sdSubStrong)
                                .foregroundStyle(Color.sdText)
                            Spacer(minLength: SDSpace.s)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.sdSubText.opacity(0.6))
                        }
                        .padding(SDSpace.l)
                        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    PostSummaryList(posts: mealPosts) { app.openCommunity(channel: "meal") }
                }
            }
        }
    }

    private func loadPosts() async {
        if DebugScreenshot.screen != nil, !community.isJoined {
            latestPosts = Array(DebugScreenshot.samplePosts.prefix(3))
            mealPosts = DebugScreenshot.samplePosts.filter { $0.channel == "meal" }
            return
        }
        guard CommunityAPI.isConfigured, let token = community.session else {
            latestPosts = []
            mealPosts = []
            return
        }
        do {
            let latest: PostsResponse = try await CommunityAPI.request(
                "GET", "/posts", query: ["scope": "all", "sort": "latest"], token: token
            )
            latestPosts = Array(latest.posts.prefix(3))
            let meal: PostsResponse = try await CommunityAPI.request(
                "GET", "/posts", query: ["scope": "all", "sort": "latest", "channel": "meal"], token: token
            )
            mealPosts = Array(meal.posts.prefix(2))
        } catch {
            community.handle(error)
        }
    }

    // MARK: 바로가기

    private var shortcuts: some View {
        HStack(alignment: .top, spacing: 0) {
            Button {
                app.open(.timetable)
            } label: {
                ShortcutLabel(title: "시간표", systemImage: "calendar.day.timeline.left")
            }
            Button {
                app.mealMode = .weekly
                app.open(.meal)
            } label: {
                ShortcutLabel(title: "주간 급식", systemImage: "fork.knife")
            }
            NavigationLink(value: HomeRoute.schedule) {
                ShortcutLabel(title: "학사 일정", systemImage: "calendar")
            }
            Button {
                app.openCommunity(channel: nil)
            } label: {
                ShortcutLabel(title: "커뮤니티", systemImage: "bubble.left.and.bubble.right")
            }
            NavigationLink(value: HomeRoute.schoolInfo) {
                ShortcutLabel(title: "학교 정보", systemImage: "building.columns")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -SDSpace.s)
    }
}

// MARK: - 지금 수업 블록

/// 홈에서 가장 눈에 띄는 블루 카드. 남은 시간을 큰 숫자로 보여 준다.
private struct NowBlock: View {
    let moment: ClassMoment
    let settings: PeriodSettings
    let isWeekend: Bool
    let tomorrowFirst: DisplayPeriod?

    var body: some View {
        switch moment {
        case .inClass(let current, let minutesLeft, let progress, let next):
            let range = settings.range(for: current)
            filled {
                headline(
                    eyebrow: "지금 \(current.period)교시 · 수업 중", title: current.subject,
                    detail: [settings.label(for: current), current.room].filter { !$0.isEmpty }.joined(separator: " · "),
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
                    footer(label: "다음", text: "\(next.period)교시 \(next.subject)",
                           trailing: PeriodSettings.clock(settings.range(for: next).start))
                } else {
                    footer(label: "안내", text: "오늘 마지막 수업이에요", trailing: nil)
                }
            }
        case .upcoming(let next, let minutesUntil, let isFirst):
            filled {
                headline(
                    eyebrow: isFirst ? "첫 수업 · \(next.period)교시" : "쉬는 시간 · 다음 \(next.period)교시",
                    title: next.subject,
                    detail: [settings.label(for: next), next.room].filter { !$0.isEmpty }.joined(separator: " · "),
                    number: ClassMoment.durationText(minutesUntil), unit: "뒤 시작"
                )
                if !next.memo.isEmpty {
                    footer(label: "메모", text: next.memo, trailing: nil)
                }
            }
        case .finished(let lastPeriod):
            plain(
                systemImage: "checkmark.circle.fill",
                title: "오늘 수업을 모두 마쳤어요",
                message: tomorrowFirst.map { "내일 첫 수업은 \($0.period)교시 \($0.subject) · \(PeriodSettings.clock(settings.range(for: $0).start))" }
                    ?? "\(lastPeriod)교시까지 수고했어요."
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

    private func headline(eyebrow: String, title: String, detail: String, number: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            Text(eyebrow)
                .font(.sdCaptionStrong)
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, SDSpace.xs)
                .background(Color.white.opacity(0.2), in: Capsule())
            HStack(alignment: .bottom, spacing: SDSpace.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(detail)
                        .font(.sdSub)
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                Spacer(minLength: SDSpace.s)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(number)
                        .font(.sdDisplayNumber)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(unit)
                        .font(.sdCaptionStrong)
                        .foregroundStyle(.white.opacity(0.85))
                }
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
        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.hero, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 오늘의 시간표 요약 리스트

/// 지금 · 다음 수업을 중심으로 4교시까지만 보여 준다.
private struct TodayList: View {
    let periods: [DisplayPeriod]
    let statuses: [Int: PeriodStatus]
    let settings: PeriodSettings
    let onMore: () -> Void

    private var visible: [DisplayPeriod] {
        let focus = periods.firstIndex { (statuses[$0.period] ?? .normal) != .done } ?? max(periods.count - 1, 0)
        let start = min(max(focus - 1, 0), max(periods.count - 4, 0))
        return Array(periods[start..<min(start + 4, periods.count)])
    }

    var body: some View {
        let shown = visible
        VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                row(item, status: statuses[item.period] ?? .normal)
                if index < shown.count - 1 { SDMenuDivider(inset: 52) }
            }
            if shown.count < periods.count {
                Button(action: onMore) {
                    Text("나머지 \(periods.count - shown.count)개 수업 보기")
                        .font(.sdCaptionStrong)
                        .foregroundStyle(Color.sdPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Rectangle().fill(Color.sdSeparator).frame(height: 1) }
            }
        }
    }

    private func row(_ item: DisplayPeriod, status: PeriodStatus) -> some View {
        let tone = SubjectColor.tone(index: item.colorIndex, subject: item.subject)
        let isCurrent = status == .current
        let isDone = status == .done
        return HStack(spacing: SDSpace.m) {
            Text("\(item.period)")
                .font(.sdNumber)
                .foregroundStyle(isCurrent ? Color.white : (isDone ? Color.sdSubText : Color.sdSecondaryText))
                .frame(width: 36, height: 36)
                .background(isCurrent ? Color.sdHero : Color.sdFill, in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    // 과목 색은 작은 점으로만 (시간표 탭과 같은 색)
                    if !isCurrent && !isDone {
                        Circle().fill(tone.ink).frame(width: 8, height: 8)
                            .overlay(Circle().strokeBorder(Color.sdBackground, lineWidth: 2))
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.subject)
                    .font(.sdBodyStrong)
                    .foregroundStyle(isDone ? Color.sdSubText : Color.sdText)
                    .lineLimit(1)
                Text([settings.label(for: item), item.room].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSubText)
                    .lineLimit(1)
            }
            Spacer(minLength: SDSpace.s)
            if isCurrent {
                SDTag(text: "수업 중", foreground: .white, background: .sdHero)
            } else if status == .next {
                SDTag(text: "다음", foreground: .sdPrimary, background: .sdPrimarySoft)
            } else if isDone {
                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Color.sdSubText.opacity(0.7))
            }
        }
        .padding(.vertical, SDSpace.m)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 홈 급식 한 끼

private struct HomeMealBlock: View {
    let meal: Meal
    @Environment(AppState.self) private var app

    /// "탄수화물(g) : 90.0" → "탄수화물 90g"
    private var nutrientSummary: String? {
        let wanted = ["탄수화물", "단백질", "지방"]
        let parts: [String] = meal.nutrients.compactMap { line in
            guard let name = wanted.first(where: { line.hasPrefix($0) }) else { return nil }
            let unit = line.contains("(g)") ? "g" : ""
            guard let value = line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
            return "\(name) \(value)\(unit)"
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.m) {
            HStack(spacing: SDSpace.s) {
                SDIconTile(systemImage: meal.systemImage, size: 28, shape: .circle)
                Text(meal.displayTypeName)
                    .font(.sdCardTitle)
                    .foregroundStyle(Color.sdText)
                Spacer()
                if let calories = meal.calories {
                    Text(calories)
                        .font(.sdCaption)
                        .monospacedDigit()
                        .foregroundStyle(Color.sdSubText)
                }
            }
            // 메뉴는 이름만 칩으로 나열하고, 길면 자연스럽게 줄을 바꾼다.
            SDFlowLayout(spacing: 6) {
                ForEach(meal.dishes) { dish in
                    let mark = app.mark(for: dish.name)
                    HStack(spacing: 4) {
                        Text(dish.name)
                            .font(.sdSub.weight(mark == .favorite ? .bold : .medium))
                            .foregroundStyle(mark == .disliked ? Color.sdSubText : Color.sdText)
                        if mark == .favorite {
                            Image(systemName: "heart.fill").font(.caption2).foregroundStyle(Color.sdPrimary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.chip, style: .continuous))
                }
            }
            if let nutrientSummary {
                Text(nutrientSummary)
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSubText)
            }
        }
        .padding(.vertical, SDSpace.m)
    }
}

// MARK: - 글 요약 목록 (홈)

private struct PostSummaryList: View {
    let posts: [CommunityPost]
    let onOpen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(CommunityChannel.title(for: post.channel))
                                .font(.sdMicro)
                                .foregroundStyle(Color.sdPrimary)
                            Text("\(post.level.isEmpty ? "" : post.level + " · ")\(CommunityTime.relative(post.created_at))")
                                .font(.caption)
                                .foregroundStyle(Color.sdSubText)
                        }
                        Text(post.title)
                            .font(.sdBodyStrong)
                            .foregroundStyle(Color.sdText)
                            .lineLimit(1)
                        HStack(spacing: SDSpace.m) {
                            Label("\(post.like_count)", systemImage: "heart")
                            Label("\(post.comment_count)", systemImage: "bubble.right")
                        }
                        .font(.sdCaption)
                        .monospacedDigit()
                        .foregroundStyle(Color.sdSubText)
                    }
                    .padding(.vertical, SDSpace.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if index < posts.count - 1 { SDMenuDivider(inset: 0) }
            }
        }
    }
}

// MARK: - 바로가기

private struct ShortcutLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: SDSpace.s) {
            SDIconTile(systemImage: systemImage, size: 48, isBrand: true)
            Text(title)
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdSecondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .contentShape(Rectangle())
    }
}
