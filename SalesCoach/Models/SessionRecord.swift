import Foundation

/// Where a session's AI analysis stands. Persisted so an offline / low-quality
/// capture is never lost — the transcript and audio are kept and the analysis
/// can be re-run later (auto on reconnect, or manually).
enum AnalysisStatus: String, Codable, Hashable {
    /// Coaching + CRM summary are present and final.
    case complete
    /// The AI call failed for a retryable reason (offline / server hiccup).
    /// The retry queue re-runs it when connectivity returns.
    case pending
    /// The transcript came back with low recognition confidence. Analysis was
    /// held back so we don't burn a call on garbage; the rep can analyze anyway.
    case lowConfidence
    /// The AI call failed for a non-retryable reason (bad key, blocked prompt).
    /// Needs a manual retry after the rep fixes the cause.
    case failed

    /// True when the record still needs an AI pass before it's useful.
    var needsAnalysis: Bool { self != .complete }
}

/// One recorded sales conversation and everything derived from it.
/// Persisted locally as JSON (see `SessionStore`) — no server backend.
struct SessionRecord: Identifiable, Codable, Equatable, Hashable {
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

    /// Where analysis stands (see `AnalysisStatus`).
    var analysisStatus: AnalysisStatus

    /// Average recognition confidence (0–1) of the on-device transcript, when
    /// known. Used to warn the rep about unreliable captures.
    var transcriptConfidence: Double?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        address: String? = nil,
        transcript: String,
        coaching: String,
        crmSummary: String,
        audioFileName: String? = nil,
        analysisStatus: AnalysisStatus = .complete,
        transcriptConfidence: Double? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.address = address
        self.transcript = transcript
        self.coaching = coaching
        self.crmSummary = crmSummary
        self.audioFileName = audioFileName
        self.analysisStatus = analysisStatus
        self.transcriptConfidence = transcriptConfidence
    }

    // Decode defensively: records written before these fields existed (or hand-
    // edited JSON) still load, defaulting to a completed analysis.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        address = try c.decodeIfPresent(String.self, forKey: .address)
        transcript = try c.decode(String.self, forKey: .transcript)
        coaching = try c.decode(String.self, forKey: .coaching)
        crmSummary = try c.decode(String.self, forKey: .crmSummary)
        audioFileName = try c.decodeIfPresent(String.self, forKey: .audioFileName)
        analysisStatus = try c.decodeIfPresent(AnalysisStatus.self, forKey: .analysisStatus) ?? .complete
        transcriptConfidence = try c.decodeIfPresent(Double.self, forKey: .transcriptConfidence)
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
