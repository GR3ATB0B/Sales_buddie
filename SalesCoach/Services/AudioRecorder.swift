import Foundation
import AVFoundation

/// Records microphone audio to a file, configured for background/pocket use.
///
/// Uses `.playAndRecord` + background `audio` mode (declared in Info.plist) so
/// recording continues with the screen locked. Handles interruptions (an
/// incoming phone call) by pausing and resuming instead of losing the session.
final class AudioRecorder: NSObject {

    enum RecorderError: LocalizedError {
        case permissionDenied
        case sessionConfiguration(Error)
        case recorderCreation(Error)

        var errorDescription: String? {
            switch self {
            case .permissionDenied:
                return "Microphone access was denied. Enable it in Settings to record."
            case .sessionConfiguration(let e):
                return "Couldn't configure the audio session: \(e.localizedDescription)"
            case .recorderCreation(let e):
                return "Couldn't start recording: \(e.localizedDescription)"
            }
        }
    }

    private var recorder: AVAudioRecorder?
    private var wasInterrupted = false

    /// Filename (not full path) of the most recent recording.
    private(set) var currentFileName: String?

    var isRecording: Bool { recorder?.isRecording ?? false }

    // MARK: - Permission

    /// Requests microphone permission. Returns `true` if granted.
    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - Recording

    /// Begins recording to a new file. Throws if permission is missing or the
    /// session can't be configured.
    func start() async throws {
        guard await requestPermission() else {
            throw RecorderError.permissionDenied
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.allowBluetooth, .defaultToSpeaker]
            )
            try session.setActive(true, options: [])
        } catch {
            throw RecorderError.sessionConfiguration(error)
        }

        registerInterruptionObserver()

        let fileName = "recording-\(UUID().uuidString).m4a"
        let url = Self.documentsDirectory.appendingPathComponent(fileName)

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]

        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.record()
            self.recorder = recorder
            self.currentFileName = fileName
            self.wasInterrupted = false
        } catch {
            throw RecorderError.recorderCreation(error)
        }
    }

    /// Stops recording and returns the filename of the completed recording.
    @discardableResult
    func stop() -> String? {
        recorder?.stop()
        recorder = nil
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.interruptionNotification, object: nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        return currentFileName
    }

    // MARK: - Interruptions (e.g. incoming call)

    private func registerInterruptionObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
            return
        }

        switch type {
        case .began:
            // A call (or Siri, etc.) started — pause and remember so we can resume.
            wasInterrupted = recorder?.isRecording ?? false
            recorder?.pause()
        case .ended:
            guard wasInterrupted else { return }
            let options: AVAudioSession.InterruptionOptions
            if let raw = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                options = AVAudioSession.InterruptionOptions(rawValue: raw)
            } else {
                options = []
            }
            if options.contains(.shouldResume) {
                try? AVAudioSession.sharedInstance().setActive(true, options: [])
                recorder?.record()
            }
            wasInterrupted = false
        @unknown default:
            break
        }
    }

    // MARK: - Helpers

    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func fileURL(for fileName: String) -> URL {
        documentsDirectory.appendingPathComponent(fileName)
    }
}

extension AudioRecorder: AVAudioRecorderDelegate {
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        // Encoding failures are surfaced when the coordinator inspects the file;
        // nothing to do here beyond letting the recording stop.
    }
}
