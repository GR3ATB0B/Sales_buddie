import Foundation
import Speech

/// On-device speech-to-text via `SFSpeechRecognizer`.
///
/// `requiresOnDeviceRecognition = true` keeps audio on the phone and works
/// without signal. Tradeoff: lower accuracy than a cloud model, especially with
/// background noise (dogs, traffic, doors). If quality proves bad in the field,
/// the phase-2 fallback is a cloud transcription API — see the note in `transcribe`.
final class TranscriptionService {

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

    /// Transcribes a recorded audio file entirely on-device.
    func transcribe(fileURL: URL) async throws -> String {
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

                let text = result.bestTranscription.formattedString
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    continuation.resume(throwing: TranscriptionError.emptyTranscript)
                } else {
                    continuation.resume(returning: text)
                }
            }
        }
    }
}
