import Foundation
import Speech

/// On-device speech-to-text via `SFSpeechRecognizer`.
///
/// `requiresOnDeviceRecognition = true` keeps audio on the phone and works
/// without signal. Tradeoff: lower accuracy than a cloud model, especially with
/// background noise (dogs, traffic, doors). If quality proves bad in the field,
/// the phase-2 fallback is a cloud transcription API — see the note in `transcribe`.
final class TranscriptionService {

    /// Result of a transcription pass: the text plus an averaged recognition
    /// confidence (0–1) so callers can flag unreliable captures.
    struct Result: Equatable {
        let text: String
        let confidence: Double
    }

    /// Below this averaged confidence a transcript is treated as too unreliable
    /// to auto-send to the AI. Tuned conservatively — on-device recognition
    /// routinely reports ~0.4–0.6 even on clean speech, so this only trips on
    /// genuinely garbled captures.
    static let lowConfidenceThreshold: Double = 0.35

    enum TranscriptionError: LocalizedError {
        case permissionDenied
        case recognizerUnavailable
        case onDeviceUnsupported
        case recognitionFailed(Error)
        case emptyTranscript

        var errorDescription: String? {
            switch self {
            case .permissionDenied:
                return "Speech recognition access was denied. Enable it in Settings."
            case .recognizerUnavailable:
                return "Speech recognition isn't available on this device right now."
            case .onDeviceUnsupported:
                return "On-device transcription isn't supported for this locale."
            case .recognitionFailed(let e):
                return "Transcription failed: \(e.localizedDescription)"
            case .emptyTranscript:
                return "No speech was detected in the recording."
            }
        }
    }

    private let recognizer: SFSpeechRecognizer?

    init(locale: Locale = Locale(identifier: "en-US")) {
        self.recognizer = SFSpeechRecognizer(locale: locale)
    }

    /// Requests speech-recognition authorization.
    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// Transcribes a recorded audio file entirely on-device, returning the text
    /// and an averaged per-segment confidence.
    func transcribe(fileURL: URL) async throws -> Result {
        guard await requestPermission() else {
            throw TranscriptionError.permissionDenied
        }
        guard let recognizer, recognizer.isAvailable else {
            throw TranscriptionError.recognizerUnavailable
        }
        guard recognizer.supportsOnDeviceRecognition else {
            // FABLE: this is the fork point for the phase-2 cloud-transcription
            // fallback. If on-device quality is unacceptable in the field, route
            // here to a server Whisper-style API instead of throwing.
            throw TranscriptionError.onDeviceUnsupported
        }

        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false

        return try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    guard !didResume else { return }
                    didResume = true
                    continuation.resume(throwing: TranscriptionError.recognitionFailed(error))
                    return
                }
                guard let result, result.isFinal else { return }
                guard !didResume else { return }
                didResume = true

                let transcription = result.bestTranscription
                let text = transcription.formattedString
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    continuation.resume(throwing: TranscriptionError.emptyTranscript)
                } else {
                    let confidence = Self.averageConfidence(of: transcription)
                    continuation.resume(returning: Result(text: text, confidence: confidence))
                }
            }
        }
    }

    /// Averages the per-segment confidence scores. Segments with a reported 0
    /// (SFSpeechRecognizer's "unscored") are ignored so they don't drag the
    /// average down artificially; if nothing is scored we return 1 (no signal
    /// to distrust) rather than falsely flagging the capture.
    private static func averageConfidence(of transcription: SFTranscription) -> Double {
        let scored = transcription.segments
            .map { Double($0.confidence) }
            .filter { $0 > 0 }
        guard !scored.isEmpty else { return 1 }
        return scored.reduce(0, +) / Double(scored.count)
    }
}
