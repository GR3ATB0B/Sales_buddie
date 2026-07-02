import Foundation
import Network

/// Lightweight reachability watcher backed by `NWPathMonitor`. Used by the
/// coordinator to drain the "pending analysis" retry queue the moment signal
/// comes back after an offline capture.
final class NetworkMonitor {

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.example.SalesCoach.network-monitor")

    /// Current reachability, updated on the monitor's queue.
    private(set) var isConnected: Bool = true

    /// Called on the main actor each time connectivity is *regained*
    /// (unsatisfied → satisfied). Not called for the initial satisfied state.
    var onReconnect: (() -> Void)?

    private var started = false

    func start() {
        guard !started else { return }
        started = true

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let nowConnected = path.status == .satisfied
            let wasConnected = self.isConnected
            self.isConnected = nowConnected

            if nowConnected && !wasConnected {
                let callback = self.onReconnect
                Task { @MainActor in callback?() }
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
