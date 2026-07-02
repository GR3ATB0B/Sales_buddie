import SwiftUI

@main
struct SalesCoachApp: App {

    @StateObject private var store: SessionStore
    @StateObject private var coordinator: RecordingCoordinator
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = SessionStore()
        _store = StateObject(wrappedValue: store)
        _coordinator = StateObject(wrappedValue: RecordingCoordinator(store: store))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(coordinator)
                // The Shortcut (Action Button / Back Tap) opens the app via the
                // salescoach:// URL scheme; route it to the coordinator.
                .onOpenURL { url in
                    if let action = TriggerAction(url: url) {
                        coordinator.handle(action)
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            // Coming back to the foreground is a good moment to drain any
            // analyses that were left pending while offline.
            if phase == .active {
                coordinator.retryPendingAnalyses()
            }
        }
    }
}

/// Two-tab shell: the recording home screen and the session history.
struct RootView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Record", systemImage: "mic.circle") }
            HistoryView()
                .tabItem { Label("History", systemImage: "list.bullet") }
        }
    }
}
