import SwiftUI

@main
struct PickoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var auth = AuthStore()
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(app)
                .tint(Theme.Palette.ink)
                .task {
                    await auth.restore()
                    await app.bootstrap()
                    if auth.isSignedIn { try? await app.loadWishlist() }
                }
        }
    }
}
