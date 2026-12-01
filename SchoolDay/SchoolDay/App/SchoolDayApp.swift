import SwiftUI

@main
struct SchoolDayApp: App {
    @State private var app = AppState()
    @State private var community = CommunityStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(community)
                .preferredColorScheme(app.colorScheme)
                .tint(Color.sdPrimary)
        }
    }
}

/// 학교를 등록했으면 메인 탭, 아니면 온보딩.
struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    /// 알림 내용에 영향을 주는 값이 바뀌면 달라지는 키
    private var notificationKey: Int {
        var hasher = Hasher()
        hasher.combine(app.profile)
        hasher.combine(app.notificationSettings)
        hasher.combine(app.timetableEdits)
        hasher.combine(app.customEvents)
        hasher.combine(app.favoriteDishes)
        hasher.combine(app.refreshToken)
        hasher.combine(scenePhase == .active)
        hasher.combine(SDCalendar.ymd(Date()))
        return hasher.finalize()
    }

    var body: some View {
        Group {
            if let profile = app.profile {
                MainTabView(profile: profile)
            } else {
                SchoolSetupFlow(mode: .onboarding) { profile in
                    app.saveProfile(profile)
                }
            }
        }
        .animation(.default, value: app.profile == nil)
        .onOpenURL { app.handle(url: $0) }
        .task(id: notificationKey) {
            // 연달아 바뀌는 동안에는 기다렸다가 한 번만 다시 예약한다.
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled || scenePhase != .active { return }
            await NotificationScheduler.reschedule(app: app)
        }
    }
}

struct MainTabView: View {
    @Environment(AppState.self) private var app
    let profile: StudentProfile

    var body: some View {
        TabView(selection: Binding(get: { app.selectedTab }, set: { app.selectedTab = $0 })) {
            HomeView(profile: profile)
                .tabItem { Label("홈", systemImage: "house.fill") }
                .tag(AppTab.home)

            TimetableView(profile: profile)
                .tabItem { Label("시간표", systemImage: "calendar.day.timeline.left") }
                .tag(AppTab.timetable)

            MealView(profile: profile)
                .tabItem { Label("급식", systemImage: "fork.knife") }
                .tag(AppTab.meal)

            CommunityView(profile: profile)
                .tabItem { Label("커뮤니티", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(AppTab.community)

            MyView(profile: profile)
                .tabItem { Label("MY", systemImage: "person.fill") }
                .tag(AppTab.my)
        }
        .sensoryFeedback(.selection, trigger: app.selectedTab)
    }
}
