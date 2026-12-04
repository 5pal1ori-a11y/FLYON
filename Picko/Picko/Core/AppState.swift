import SwiftUI

/// 로그인 상태
@MainActor
final class AuthStore: ObservableObject {
    @Published private(set) var user: User?
    @Published private(set) var isRestoring = true

    var isSignedIn: Bool { user != nil }

    func restore() async {
        await APIClient.shared.setSessionExpiredHandler { [weak self] in
            await self?.sessionExpired()
        }
        if await APIClient.shared.hasSession {
            user = try? await APIClient.shared.get("/users/me")
        }
        isRestoring = false
    }

    private func sessionExpired() {
        user = nil
    }

    private func apply(_ response: TokenResponse) async {
        await APIClient.shared.setTokens(access: response.accessToken, refresh: response.refreshToken)
        user = response.user
        PushManager.shared.registerIfAuthorized()
    }

    struct EmailBody: Encodable {
        let mode: String
        let email: String
        let password: String
        let displayName: String?
        let agreeTerms: Bool
        let agreePrivacy: Bool
        let confirmAge14: Bool
    }

    func signInWithEmail(email: String, password: String) async throws {
        let body = EmailBody(mode: "login", email: email, password: password, displayName: nil, agreeTerms: false, agreePrivacy: false, confirmAge14: false)
        await apply(try await APIClient.shared.post("/auth/email", body: body))
    }

    func signUpWithEmail(email: String, password: String, name: String?) async throws {
        let body = EmailBody(mode: "signup", email: email, password: password, displayName: name, agreeTerms: true, agreePrivacy: true, confirmAge14: true)
        await apply(try await APIClient.shared.post("/auth/email", body: body))
    }

    struct AppleBody: Encodable {
        let identityToken: String
        let authorizationCode: String?
        let displayName: String?
        let agreeTerms: Bool
        let agreePrivacy: Bool
        let confirmAge14: Bool
    }

    /// consented: 가입 동의 화면을 거쳤는지. 기존 회원은 동의 없이도 로그인된다.
    func signInWithApple(identityToken: String, authorizationCode: String?, name: String?, consented: Bool) async throws {
        let body = AppleBody(identityToken: identityToken, authorizationCode: authorizationCode, displayName: name,
                             agreeTerms: consented, agreePrivacy: consented, confirmAge14: consented)
        await apply(try await APIClient.shared.post("/auth/apple", body: body))
    }

    func signOut() async {
        if let token = await APIClient.shared.currentRefreshToken() {
            try? await APIClient.shared.postVoid("/auth/logout", body: ["refresh_token": token])
        }
        await APIClient.shared.setTokens(access: nil, refresh: nil)
        user = nil
    }

    func deleteAccount() async throws {
        try await APIClient.shared.delete("/users/me")
        await APIClient.shared.setTokens(access: nil, refresh: nil)
        user = nil
    }

    func updateName(_ name: String) async throws {
        user = try await APIClient.shared.patch("/users/me", body: ["display_name": name])
    }
}

/// 앱 전역 상태: 서버 설정, 카테고리, 비교함, 관심 상품, 최근 기록
@MainActor
final class AppState: ObservableObject {
    @Published var config: ServerConfig?
    @Published var configError: APIError?
    @Published var categories: [Category] = []
    @Published var compareTray: [Product] = []
    @Published var wishlist: [WishlistItem] = []
    @Published var recentSearches: [String] = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? []
    @Published var recentProducts: [Product] = []
    @Published var selectedTab: AppTab = .home
    @Published var toast: String?
    @Published var showLogin = false

    static let maxCompare = 4

    func bootstrap() async {
        async let config: ServerConfig = APIClient.shared.get("/config")
        async let categories: [Category] = APIClient.shared.get("/categories")
        do {
            self.config = try await config
            self.categories = try await categories
            configError = nil
        } catch let error as APIError {
            configError = error
        } catch {}
        if let data = UserDefaults.standard.data(forKey: "recentProducts"),
           let saved = try? JSONDecoder().decode([Product].self, from: data) {
            recentProducts = saved
        }
    }

    // MARK: 최근 기록(기기에만 저장)
    func rememberSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0 == trimmed }
        recentSearches.insert(trimmed, at: 0)
        recentSearches = Array(recentSearches.prefix(10))
        UserDefaults.standard.set(recentSearches, forKey: "recentSearches")
    }

    func clearRecentSearches() {
        recentSearches = []
        UserDefaults.standard.removeObject(forKey: "recentSearches")
    }

    func rememberProduct(_ product: Product) {
        guard !product.isMock || AppConfig.isDebug else { return }
        recentProducts.removeAll { $0.id == product.id }
        recentProducts.insert(product, at: 0)
        recentProducts = Array(recentProducts.prefix(10))
        if let data = try? JSONEncoder().encode(recentProducts) {
            UserDefaults.standard.set(data, forKey: "recentProducts")
        }
    }

    func clearLocalHistory() {
        clearRecentSearches()
        recentProducts = []
        UserDefaults.standard.removeObject(forKey: "recentProducts")
    }

    // MARK: 비교함
    func isInCompare(_ product: Product) -> Bool {
        compareTray.contains { $0.id == product.id }
    }

    func toggleCompare(_ product: Product) {
        if let index = compareTray.firstIndex(where: { $0.id == product.id }) {
            compareTray.remove(at: index)
        } else if compareTray.count >= Self.maxCompare {
            show("비교는 최대 \(Self.maxCompare)개까지 담을 수 있어요")
        } else {
            compareTray.append(product)
            Haptics.tap()
            show("비교함에 담았어요 (\(compareTray.count)/\(Self.maxCompare))")
        }
    }

    // MARK: 관심 상품
    func isWished(_ product: Product) -> Bool {
        wishlist.contains { $0.product.id == product.id }
    }

    func loadWishlist() async throws {
        wishlist = try await APIClient.shared.get("/wishlists")
    }

    /// 로그인이 필요하면 false 를 돌려준다(호출부가 로그인 화면을 띄운다)
    func toggleWish(_ product: Product, signedIn: Bool) async -> Bool {
        guard signedIn else { return false }
        do {
            if let item = wishlist.first(where: { $0.product.id == product.id }) {
                try await APIClient.shared.delete("/wishlists/\(item.id)")
                wishlist.removeAll { $0.id == item.id }
                show("관심 상품에서 뺐어요")
            } else {
                let item: WishlistItem = try await APIClient.shared.post("/wishlists", body: ["product_id": product.id])
                wishlist.insert(item, at: 0)
                Haptics.success()
                show("관심 상품에 저장했어요")
            }
        } catch let error as APIError {
            show(error.message)
        } catch {}
        return true
    }

    func show(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == message { toast = nil }
        }
    }
}

enum AppTab: Hashable {
    case home, explore, compare, wishlist, my
}

/// 화면 이동 목적지
enum Route: Hashable {
    case chat(initial: String?, conversationId: Int?)
    case search(query: String)
    case category(Category)
    case product(Product, recommendation: Recommendation?)
    case comparison
    case cart
    case my(MyRoute)
}

enum MyRoute: Hashable {
    case preferences, history, conversations, notifications, coupons, plans, affiliate, privacy
}
