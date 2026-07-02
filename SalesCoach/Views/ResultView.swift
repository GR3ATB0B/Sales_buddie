import SwiftUI

/// Shown after processing: coaching feedback on screen, plus the CRM summary in
/// a text block with a one-tap Copy button. When analysis hasn't completed
/// (offline / low-quality audio) it shows a status banner with a retry action.
struct ResultView: View {
    let record: SessionRecord
    var onDismiss: () -> Void

    @EnvironmentObject private var coordinator: RecordingCoordinator
    @State private var didCopy = false

    private var isAnalyzing: Bool { coordinator.analyzingIDs.contains(record.id) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if record.analysisStatus.needsAnalysis {
                        PendingAnalysisBanner(
                            status: record.analysisStatus,
                            isAnalyzing: isAnalyzing
                        ) {
                            coordinator.retryAnalysis(for: record)
                        }
                    } else {
                        if let warning = lowConfidenceWarning {
                            Text(warning)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                        }

                        section(title: "Coaching feedback", systemImage: "figure.wave") {
                            Text(record.coaching)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        section(title: "CRM summary", systemImage: "doc.on.clipboard") {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(record.crmSummary)
                                    .font(.body.monospaced())
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(RoundedRectangle(cornerRadius: 10))

                                Button {
                                    copyCRMSummary()
                                } label: {
                                    Label(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }

                    DisclosureGroup("Transcript") {
                        Text(record.transcript)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                }
                .padding()
            }
            .navigationTitle("Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { onDismiss() }
                }
            }
        }
    }

    /// Shown when analysis ran but the underlying transcript was shaky.
    private var lowConfidenceWarning: String? {
        guard let confidence = record.transcriptConfidence,
              confidence < TranscriptionService.lowConfidenceThreshold else {
            return nil
        }
        return "Heads up: the audio was noisy, so the transcript (and this summary) may be off."
    }

    @ViewBuilder
    private func section<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            content()
        }
    }

    private func copyCRMSummary() {
        UIPasteboard.general.string = record.crmSummary
        withAnimation { didCopy = true }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation { didCopy = false }
        }
    }
}
