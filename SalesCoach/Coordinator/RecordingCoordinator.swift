import Foundation
import UIKit

/// Orchestrates the full flow: trigger → record → transcribe → analyze → save.
/// Owns the app's `RecordingState` and is the single object the URL scheme and
/// the UI both talk to.
@MainActor
final class RecordingCoordinator: ObservableObject {

    @Published private(set) var state: RecordingState = .idle

    /// Grace window for the Back Tap trigger. A second identical `start` within
    /// this window cancels an accidental pocket bump (spec's debounce). The
    /// Action Button is a distinct physical button and doesn't need this, but
    /// the debounce is harmless there.
    private let debounceWindow: TimeInterval = 2.0

    private let recorder: AudioRecorder
    private let transcriber: TranscriptionService
    private let gemini: GeminiService
    private let store: SessionStore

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

        do {
            let transcript = try await transcriber.transcribe(fileURL: url)
            let analysis = try await gemini.analyze(transcript: transcript)

            let record = SessionRecord(
                transcript: transcript,
                coaching: analysis.coaching,
                crmSummary: analysis.crmSummary,
                audioFileName: fileName
            )
            store.add(record)
            state = .done(record)
        } catch {
            // FABLE: edge cases (empty/low-confidence transcript, offline queuing
            // when the cloud call fails) get richer handling here. For now we
            // surface the error and keep the audio file so nothing is lost.
            state = .error(error.localizedDescription)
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
