import SwiftUI

@main
struct SalesCoachApp: App {

    @StateObject private var store: SessionStore
    @StateObject private var coordinator: RecordingCoordinator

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
