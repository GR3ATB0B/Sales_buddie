import Foundation

/// Local persistence for `SessionRecord`s. Stores everything as a single JSON
/// file in the app's Documents directory — no server backend needed.
///
/// `@MainActor` + `@Published` so SwiftUI views observe it directly.
@MainActor
final class SessionStore: ObservableObject {

    @Published private(set) var sessions: [SessionRecord] = []

    private let fileURL: URL

    init(fileName: String = "sessions.json") {
        self.fileURL = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
        load()
    }

    // MARK: - Mutations

    func add(_ session: SessionRecord) {
        sessions.insert(session, at: 0) // newest first
        save()
    }

    func update(_ session: SessionRecord) {
        guard let idx = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions[idx] = session
        save()
    }

    func delete(_ session: SessionRecord) {
        sessions.removeAll { $0.id == session.id }
        // Best-effort cleanup of the associated audio file.
        if let name = session.audioFileName {
            try? FileManager.default.removeItem(at: AudioRecorder.fileURL(for: name))
        }
        save()
    }

    /// Case-insensitive search across address and transcript.
    func search(_ query: String) -> [SessionRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sessions }
        return sessions.filter { session in
            (session.address?.localizedCaseInsensitiveContains(trimmed) ?? false)
            || session.transcript.localizedCaseInsensitiveContains(trimmed)
        }
    }

    // MARK: - Disk I/O

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([SessionRecord].self, from: data) {
            sessions = decoded.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(sessions) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}
