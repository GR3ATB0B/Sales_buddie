import Foundation

/// One recorded sales conversation and everything derived from it.
/// Persisted locally as JSON (see `SessionStore`) — no server backend.
struct SessionRecord: Identifiable, Codable, Equatable {
    let id: UUID
    var createdAt: Date

    /// Optional address / label the rep can attach so history is searchable.
    var address: String?

    /// On-device transcript from `SFSpeechRecognizer`.
    var transcript: String

    /// Private pitch coaching — for the rep's eyes only.
    var coaching: String

    /// CRM-ready summary formatted to paste into SalesRabbit's notes field.
    var crmSummary: String

    /// Filename (not full path) of the recorded audio inside the app's
    /// Documents directory. Stored as a relative name so it survives the
    /// container path changing between installs.
    var audioFileName: String?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        address: String? = nil,
        transcript: String,
        coaching: String,
        crmSummary: String,
        audioFileName: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.address = address
        self.transcript = transcript
        self.coaching = coaching
        self.crmSummary = crmSummary
        self.audioFileName = audioFileName
    }
}

extension SessionRecord {
    /// Short title for the history list.
    var displayTitle: String {
        if let address, !address.trimmingCharacters(in: .whitespaces).isEmpty {
            return address
        }
        return Self.titleFormatter.string(from: createdAt)
    }

    private static let titleFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
