import SwiftUI

/// Shown after processing: coaching feedback on screen, plus the CRM summary in
/// a text block with a one-tap Copy button.
struct ResultView: View {
    let record: SessionRecord
    var onDismiss: () -> Void

    @State private var didCopy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section(title: "Coaching feedback", systemImage: "figure.wave") {
                        Text(record.coaching)
                            .font(.body)
                    }

                    section(title: "CRM summary", systemImage: "doc.on.clipboard") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(record.crmSummary)
                                .font(.body)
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
