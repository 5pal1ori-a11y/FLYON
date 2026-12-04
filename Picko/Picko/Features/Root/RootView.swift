import SwiftUI

/// 탭마다 하나씩 갖는 화면 이동 경로
@MainActor
final class Router: ObservableObject {
    @Published var path: [Route] = []

    func push(_ route: Route) { path.append(route) }
    func popToRoot() { path.removeAll() }
}

struct RootView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var auth: AuthStore

    @StateObject private var homeRouter = Router()
    @StateObject private var exploreRouter = Router()
    @StateObject private var compareRouter = Router()
    @StateObject private var wishlistRouter = Router()
    @StateObject private var myRouter = Router()

    var body: some View {
        TabView(selection: $app.selectedTab) {
            TabRoot(router: homeRouter) { HomeView() }
                .tabItem { Label("홈", systemImage: "house") }
                .tag(AppTab.home)
            TabRoot(router: exploreRouter) { ExploreView() }
                .tabItem { Label("탐색", systemImage: "square.grid.2x2") }
                .tag(AppTab.explore)
            TabRoot(router: compareRouter) { CompareView() }
                .tabItem { Label("비교", systemImage: "rectangle.split.2x1") }
                .badge(app.compareTray.count)
                .tag(AppTab.compare)
            TabRoot(router: wishlistRouter) { WishlistView() }
                .tabItem { Label("관심", systemImage: "heart") }
                .tag(AppTab.wishlist)
            TabRoot(router: myRouter) { MyView() }
                .tabItem { Label("마이", systemImage: "person") }
                .tag(AppTab.my)
        }
        .overlay(alignment: .bottom) { toast }
        .animation(.easeOut(duration: 0.2), value: app.toast)
        .sheet(isPresented: $app.showLogin) { AuthView() }
        .onChange(of: auth.isSignedIn) { _, signedIn in
            if signedIn {
                Task { try? await app.loadWishlist() }
            } else {
                app.wishlist = []
            }
        }
        .task { await applyDebugShot() }
    }

    @ViewBuilder
    private var toast: some View {
        if let message = app.toast {
            Text(message)
                .textStyle(.callout, color: Theme.Palette.onInk)
                .padding(.horizontal, Theme.Space.md)
                .padding(.vertical, Theme.Space.sm)
                .background(Theme.Palette.ink, in: Capsule())
                .padding(.bottom, 64)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .accessibilityAddTraits(.isStaticText)
        }
    }

    /// 시뮬레이터 스크린샷용(디버그 빌드 전용). 실행 인자 -screenshotScreen <이름>
    private func applyDebugShot() async {
        guard let screen = DebugShot.screen else { return }
        switch screen {
        case "explore": app.selectedTab = .explore
        case "wishlist": app.selectedTab = .wishlist
        case "my": app.selectedTab = .my
        case "login": app.showLogin = true
        case "chat": homeRouter.push(.chat(initial: "15만 원 이하 무선 이어폰 추천해줘", conversationId: nil))
        case "search": homeRouter.push(.search(query: "무선 이어폰"))
        case "product", "compare":
            let query: [String: String?] = ["q": "무선 이어폰"]
            guard let result: SearchResponse = try? await APIClient.shared.get("/products/search", query: query) else { return }
            if screen == "product", let first = result.products.first {
                homeRouter.push(.product(first, recommendation: nil))
            } else if screen == "compare" {
                app.compareTray = Array(result.products.prefix(3))
                app.selectedTab = .compare
            }
        default: break
        }
    }
}

struct TabRoot<Content: View>: View {
    @ObservedObject var router: Router
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationStack(path: $router.path) {
            content()
                .navigationDestination(for: Route.self) { route in
                    RouteView(route: route)
                }
        }
        .environmentObject(router)
    }
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .chat(let initial, let conversationId):
            ChatView(initialMessage: initial, conversationId: conversationId)
        case .search(let query):
            SearchResultsView(source: .query(query))
        case .category(let category):
            SearchResultsView(source: .category(category))
        case .product(let product, let recommendation):
            ProductDetailView(product: product, recommendation: recommendation)
        case .comparison:
            CompareView()
        case .cart:
            CartScanView()
        case .my(let destination):
            switch destination {
            case .preferences: PreferencesView()
            case .history: HistoryView()
            case .conversations: ConversationsView()
            case .notifications: NotificationSettingsView()
            case .coupons: CouponsView()
            case .plans: PlansView()
            case .affiliate: AffiliateNoticeView()
            case .privacy: PrivacySettingsView()
            }
        }
    }
}
