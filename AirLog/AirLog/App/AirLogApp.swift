import SwiftUI
import UIKit

@main
struct AirLogApp: App {
    @State private var store = FlightStore()

    init() {
        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(Palette.surface)
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar

        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = UIColor(Palette.background)
        navigation.shadowColor = .clear
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView()
                    .tabItem { Label("홈", systemImage: "airplane.departure") }
                RegisterView()
                    .tabItem { Label("항공편 등록", systemImage: "text.viewfinder") }
                MyView()
                    .tabItem { Label("마이", systemImage: "person.crop.circle") }
            }
            .environment(store)
            .tint(Palette.amber)
            .preferredColorScheme(.dark)
        }
    }
}
