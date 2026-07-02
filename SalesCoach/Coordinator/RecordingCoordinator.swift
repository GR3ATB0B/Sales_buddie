import Foundation
import UIKit

/// Orchestrates the full flow: trigger → record → transcribe → analyze → save.
/// Owns the app's `RecordingState` and is the single object the URL scheme and
/// the UI both talk to.
@MainActor
final class RecordingCoordinator: ObservableObject {

    @Published private(set) var state: RecordingState = .idle

    /// IDs of records whose analysis is currently being (re-)attempted. Views
    /// key a spinner off this so the Retry button reflects work in flight.
    @Published private(set) var analyzingIDs: Set<UUID> = []

    /// Grace window for the Back Tap trigger. A second identical `start` within
    /// this window cancels an accidental pocket bump (spec's debounce). The
    /// Action Button is a distinct physical button and doesn't need this, but
    /// the debounce is harmless there.
    private let debounceWindow: TimeInterval = 2.0

    private let recorder: AudioRecorder
    private let transcriber: TranscriptionService
    private let gemini: GeminiService
    private let store: SessionStore
    private let network = NetworkMonitor()

    private var armCancelDeadline: Date?

    init(
        recorder: AudioRecorder = AudioRecorder(),
        transcriber: TranscriptionService = TranscriptionService(),
        gemini: GeminiService = GeminiService(),
        store: SessionStore
    ) {
        self.recorder = recorder
        self.transcriber = transcriber
        self.gemini = gemini
        self.store = store

        // Drain the offline retry queue the moment connectivity returns.
        network.onReconnect = { [weak self] in
            self?.retryPendingAnalyses()
        }
        network.start()
    }

    // MARK: - Entry point for the URL scheme

    func handle(_ action: TriggerAction) {
        switch action {
        case .start: startTriggered()
        case .stop: stopTriggered()
        }
    }

    // MARK: - Start (with Back Tap debounce)

    private func startTriggered() {
        switch state {
        case .idle:
            arm()
        case .armed:
            // Second identical trigger inside the grace window = accidental bump. Cancel.
            cancelArming()
        case .recording, .processing, .done, .error:
            // Ignore stray starts while busy or showing results.
            break
        }
    }

    private func arm() {
        state = .armed
        armCancelDeadline = Date().addingTimeInterval(debounceWindow)
        buzz(.warning)

        let deadline = armCancelDeadline!
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(debounceWindow * 1_000_000_000))
            guard let self else { return }
            // Only proceed if we're still armed with the same deadline (not cancelled/superseded).
            if case .armed = self.state, self.armCancelDeadline == deadline {
                await self.beginRecording()
            }
        }
    }

    private func cancelArming() {
        armCancelDeadline = nil
        state = .idle
        buzz(.error)
    }

    private func beginRecording() async {
        armCancelDeadline = nil
        do {
            try await recorder.start()
            state = .recording
            buzz(.success)
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    // MARK: - Stop → process

    private func stopTriggered() {
        guard case .recording = state else { return }
        let fileName = recorder.stop()
        buzz(.success)
        state = .processing
        Task { await process(fileName: fileName) }
    }

    private func process(fileName: String?) async {
        guard let fileName else {
            state = .error("Recording file was missing.")
            return
        }
        let url = AudioRecorder.fileURL(for: fileName)

        // 1. Transcribe on-device. A hard failure here (no speech, permission,
        //    unsupported locale) has nothing worth saving — surface and stop.
        let transcription: TranscriptionService.Result
        do {
            transcription = try await transcriber.transcribe(fileURL: url)
        } catch {
            state = .error(error.localizedDescription)
            return
        }

        // 2. Low-confidence guard: don't spend an AI call on likely garbage.
        //    Persist the transcript so nothing is lost; the rep can analyze
        //    anyway or re-record from the result screen.
        if transcription.confidence < TranscriptionService.lowConfidenceThreshold {
            let record = SessionRecord(
                transcript: transcription.text,
                coaching: "",
                crmSummary: "",
                audioFileName: fileName,
                analysisStatus: .lowConfidence,
                transcriptConfidence: transcription.confidence
            )
            store.add(record)
            state = .done(record)
            buzz(.warning)
            return
        }

        // 3. Normal path: save a pending record first (so an offline call still
        //    leaves the transcript on disk), then run analysis.
        let base = SessionRecord(
            transcript: transcription.text,
            coaching: "",
            crmSummary: "",
            audioFileName: fileName,
            analysisStatus: .pending,
            transcriptConfidence: transcription.confidence
        )
        store.add(base)
        let finished = await finishAnalysis(for: base)
        state = .done(finished)
        buzz(finished.analysisStatus == .complete ? .success : .warning)
    }

    // MARK: - Analysis (shared by first pass, manual retry, and auto-retry)

    /// Runs the AI step for a record, updates it in the store with the result or
    /// an appropriate not-yet-done status, and returns the updated record. Also
    /// refreshes `state` if this record is the one currently on screen.
    @discardableResult
    private func finishAnalysis(for record: SessionRecord) async -> SessionRecord {
        analyzingIDs.insert(record.id)
        defer { analyzingIDs.remove(record.id) }

        var updated = record
        do {
            let analysis = try await gemini.analyze(
                transcript: record.transcript,
                address: record.address
            )
            updated.coaching = analysis.coaching
            updated.crmSummary = analysis.crmSummary
            updated.analysisStatus = .complete
        } catch let error as GeminiService.GeminiError {
            updated.analysisStatus = error.isRetryable ? .pending : .failed
        } catch {
            updated.analysisStatus = .failed
        }

        store.update(updated)
        if case .done(let shown) = state, shown.id == updated.id {
            state = .done(updated)
        }
        return updated
    }

    /// Manually re-run analysis for one record (Retry / "Analyze anyway").
    func retryAnalysis(for record: SessionRecord) {
        guard record.analysisStatus.needsAnalysis else { return }
        guard !analyzingIDs.contains(record.id) else { return }
        Task { await finishAnalysis(for: record) }
    }

    /// Drain the offline queue: re-run every record still marked `.pending`.
    /// Called on reconnect and on app foreground. `.lowConfidence` / `.failed`
    /// are deliberately excluded — those need a rep's explicit decision.
    func retryPendingAnalyses() {
        let pending = store.sessions.filter {
            $0.analysisStatus == .pending && !analyzingIDs.contains($0.id)
        }
        guard !pending.isEmpty else { return }
        Task {
            for record in pending {
                await finishAnalysis(for: record)
            }
        }
    }

    // MARK: - UI actions

    /// Dismiss the result / error and return to idle.
    func reset() {
        state = .idle
    }

    // MARK: - Haptics

    private func buzz(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
}
