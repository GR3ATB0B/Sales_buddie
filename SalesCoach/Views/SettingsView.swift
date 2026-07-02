import SwiftUI

/// Settings: enter/replace the Gemini API key (stored in the Keychain).
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var apiKey = ""
    @State private var hasStoredKey = KeychainService.hasAPIKey
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Gemini API key", text: $apiKey)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Gemini API key")
                } footer: {
                    Text(hasStoredKey
                         ? "A key is stored securely in the Keychain. Enter a new one to replace it."
                         : "Stored securely in the iOS Keychain — never in plaintext. Get a key from Google AI Studio.")
                }

                Section {
                    Button("Save key") { save() }
                        .disabled(apiKey.isEmpty)
                    if hasStoredKey {
                        Button("Remove key", role: .destructive) { removeKey() }
                    }
                }

                Section("Model") {
                    LabeledContent("AI model", value: GeminiService.model)
                    LabeledContent("Transcription", value: "On-device (SFSpeechRecognizer)")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Couldn't save key", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private func save() {
        do {
            try KeychainService.saveAPIKey(apiKey)
            apiKey = ""
            hasStoredKey = true
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func removeKey() {
        do {
            try KeychainService.deleteAPIKey()
            hasStoredKey = false
        } catch {
            saveError = error.localizedDescription
        }
    }
}
