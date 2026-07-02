import SwiftUI

/// Detail for a past session. Lets the rep add/edit an address label, re-run a
/// pending/failed analysis, and re-copy the CRM summary. Reads the record live
/// from the store so retry results appear here without navigating away.
struct SessionDetailView: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var coordinator: RecordingCoordinator
    @State private var didCopy = false

    /// The record as it was when navigated to — used as a fallback if it's
    /// removed from the store while open.
    private let initialRecord: SessionRecord

    init(record: SessionRecord) {
        self.initialRecord = record
    }

    /// Always prefer the store's copy so analysis/label edits stay in sync.
    private var record: SessionRecord {
        store.sessions.first { $0.id == initialRecord.id } ?? initialRecord
    }

    private var isAnalyzing: Bool { coordinator.analyzingIDs.contains(record.id) }

    var body: some View {
        Form {
            Section("Label") {
                TextField("Address or note", text: addressBinding)
            }

            if record.analysisStatus.needsAnalysis {
                Section {
                    PendingAnalysisBanner(
                        status: record.analysisStatus,
                        isAnalyzing: isAnalyzing
                    ) {
                        coordinator.retryAnalysis(for: record)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            } else {
                Section("Coaching feedback") {
                    Text(record.coaching)
                }

                Section("CRM summary") {
                    Text(record.crmSummary)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = record.crmSummary
                        withAnimation { didCopy = true }
                        Task {
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            withAnimation { didCopy = false }
                        }
                    } label: {
                        Label(didCopy ? "Copied" : "Copy CRM summary", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                    }
                }
            }

            Section("Transcript") {
                Text(record.transcript)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(record.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var addressBinding: Binding<String> {
        Binding(
            get: { record.address ?? "" },
            set: { newValue in
                var updated = record
                updated.address = newValue.isEmpty ? nil : newValue
                store.update(updated)
            }
        )
    }
}
