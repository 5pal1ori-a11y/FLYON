import SwiftUI
import UIKit

@main
struct AirLogApp: App {
    @State private var store = FlightStore()
    @State private var tab: Int = {
        switch DebugShot.screen {
        case "register", "register-found": return 1
        case "my": return 2
        default: return 0
        }
    }()
    @State private var debugTicket: Flight? = DebugShot.screen == "ticket"
        ? SampleData.flights(airport: "ICN", .departure, day: Date()).first : nil

    init() {
        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(Palette.background)
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                HomeView()
                    .tabItem { Label("홈", systemImage: "airplane.departure") }
                    .tag(0)
                RegisterView()
                    .tabItem { Label("항공편 등록", systemImage: "text.viewfinder") }
                    .tag(1)
                MyView()
                    .tabItem { Label("마이", systemImage: "person.crop.circle") }
                    .tag(2)
            }
            .sheet(item: $debugTicket) { TicketSheet(flight: $0).environment(store) }
            .environment(store)
            .tint(Palette.brand)
            .preferredColorScheme(.dark)
        }
    }
}
