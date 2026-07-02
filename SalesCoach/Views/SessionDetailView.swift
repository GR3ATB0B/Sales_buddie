import SwiftUI

/// Detail for a past session. Lets the rep add/edit an address label and
/// re-copy the CRM summary.
struct SessionDetailView: View {
    @EnvironmentObject private var store: SessionStore
    @State private var record: SessionRecord
    @State private var didCopy = false

    init(record: SessionRecord) {
        _record = State(initialValue: record)
    }

    var body: some View {
        Form {
            Section("Label") {
                TextField("Address or note", text: addressBinding)
            }

            Section("Coaching feedback") {
                Text(record.coaching)
            }

            Section("CRM summary") {
                Text(record.crmSummary)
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
                record.address = newValue.isEmpty ? nil : newValue
                store.update(record)
            }
        )
    }
}
