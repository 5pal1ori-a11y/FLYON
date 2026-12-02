import SwiftUI

@main
struct SayApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(router)
                .preferredColorScheme(.light)
                .tint(SayColor.primary)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router

    var body: some View {
        Group {
            if store.data.onboarded {
                MainTabView()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: store.data.onboarded)
        .fullScreenCover(item: $router.session) { session in
            Group {
                switch session {
                case .lesson(let lesson):
                    LessonPlayerView(mode: .lesson(lesson))
                case .review(let items):
                    LessonPlayerView(mode: .review(items))
                case .talk(let scenario, let mission):
                    ConversationView(scenario: scenario, mission: mission)
                }
            }
            .environmentObject(store)
            .environmentObject(router)
            .preferredColorScheme(.light)
            .tint(SayColor.primary)
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var router: Router

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor.white
        appearance.shadowColor = UIColor(red: 0.9, green: 0.91, blue: 0.93, alpha: 1)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("홈", systemImage: "house.fill") }
                .tag(0)
            LearnView()
                .tabItem { Label("학습", systemImage: "book.fill") }
                .tag(1)
            TalkHomeView()
                .tabItem { Label("AI 회화", systemImage: "waveform") }
                .tag(2)
            ReviewView()
                .tabItem { Label("복습", systemImage: "arrow.triangle.2.circlepath") }
                .tag(3)
            ProfileView()
                .tabItem { Label("프로필", systemImage: "person.fill") }
                .tag(4)
        }
    }
}

/// 로고 마크 + 워드마크
struct BrandMark: View {
    var size: CGFloat = 28

    var body: some View {
        HStack(spacing: 6) {
            Image("LogoMark")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
            Text("SAY!")
                .font(.system(size: size * 0.78, weight: .heavy))
                .foregroundStyle(SayColor.primary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("SAY!")
    }
}
