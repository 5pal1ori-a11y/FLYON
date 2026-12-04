import SwiftUI

@main
struct NextAIApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.speaker)
                .tint(.primary)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.onboarded {
                ChatView()
            } else {
                OnboardingView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.onboarded)
        .task { await model.refreshLimits() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.save() }
        }
    }
}
