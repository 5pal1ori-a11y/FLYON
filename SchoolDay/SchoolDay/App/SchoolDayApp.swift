import SwiftUI

@main
struct SchoolDayApp: App {
    @State private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(app.colorScheme)
                .tint(Color.sdPrimary)
        }
    }
}

/// 학교를 등록했으면 메인 탭, 아니면 온보딩.
struct RootView: View {
    @Environment(AppState.self) private var app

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

            MyView(profile: profile)
                .tabItem { Label("MY", systemImage: "person.fill") }
                .tag(AppTab.my)
        }
        .sensoryFeedback(.selection, trigger: app.selectedTab)
    }
}
