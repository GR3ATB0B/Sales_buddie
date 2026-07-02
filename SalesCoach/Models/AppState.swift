import Foundation

/// High-level state the whole UI keys off of. The home screen renders one big
/// indicator per case, so keep this small and unambiguous.
enum RecordingState: Equatable {
    case idle
    case armed          // trigger received, inside the debounce grace window (Back Tap safety)
    case recording
    case processing     // transcribing on-device, then calling the AI
    case done(SessionRecord)
    case error(String)

    var isBusy: Bool {
        switch self {
        case .recording, .processing, .armed: return true
        case .idle, .done, .error: return false
        }
    }
}

/// The two things the trigger can ask the app to do, parsed from the URL scheme.
enum TriggerAction {
    case start
    case stop

    /// Maps `salescoach://start` / `salescoach://stop` to an action.
    init?(url: URL) {
        guard url.scheme == "salescoach" else { return nil }
        // Accept the verb as either the host (salescoach://start) or the first
        // path component (salescoach:///start) so Shortcuts wiring is forgiving.
        let verb = url.host ?? url.pathComponents.first(where: { $0 != "/" })
        switch verb?.lowercased() {
        case "start": self = .start
        case "stop": self = .stop
        default: return nil
        }
    }
}
