import SwiftUI

@main
struct AoneApp: App {
    @StateObject private var store: AppStore
    @StateObject private var engine: AgentEngine
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = AppStore()
        _store = StateObject(wrappedValue: store)
        _engine = StateObject(wrappedValue: AgentEngine(store: store))
        Notifier.shared.install()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if DebugShot.screen == "document", let document = store.documents.first {
                    NavigationStack { DocumentDetail(documentID: document.id, inSheet: true) }
                } else if store.settings.consented {
                    RootView()
                } else {
                    ConsentView()
                }
            }
            .environmentObject(store)
            .environmentObject(engine)
            .environmentObject(Notifier.shared)
            .tint(Theme.ink)
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { store.saveNow() }
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var engine: AgentEngine
    @EnvironmentObject private var notifier: Notifier

    var body: some View {
        TabView(selection: $store.tab) {
            ChatScreen()
                .tabItem { Label("채팅", systemImage: "bubble.left") }
                .tag(AppTab.chat)
            DocumentsScreen()
                .tabItem { Label("문서", systemImage: "doc.text") }
                .tag(AppTab.documents)
            AutomationsScreen()
                .tabItem { Label("자동화", systemImage: "clock.arrow.2.circlepath") }
                .tag(AppTab.automations)
            IntegrationsScreen()
                .tabItem { Label("연결", systemImage: "square.grid.2x2") }
                .tag(AppTab.integrations)
            SettingsScreen()
                .tabItem { Label("설정", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .onChange(of: notifier.openedAutomationID) { _, id in
            runAutomation(id)
        }
        .onAppear { runAutomation(notifier.openedAutomationID) }
    }

    /// 자동화 알림을 눌러 들어왔을 때: 새 대화를 만들어 그 작업을 실행한다.
    private func runAutomation(_ id: UUID?) {
        guard let id else { return }
        notifier.openedAutomationID = nil
        guard let automation = store.automation(id), automation.enabled else { return }
        store.tab = .chat
        store.chatRequest = ChatRequest(text: automation.prompt, title: automation.title, automationID: automation.id)
    }
}
