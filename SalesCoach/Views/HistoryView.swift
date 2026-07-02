import SwiftUI

/// Simple session history list, searchable by address/date. Local storage only.
struct HistoryView: View {
    @EnvironmentObject private var store: SessionStore
    @State private var query = ""

    private var results: [SessionRecord] {
        store.search(query)
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.sessions.isEmpty {
                    ContentUnavailableView(
                        "No sessions yet",
                        systemImage: "list.bullet.rectangle",
                        description: Text("Recorded conversations will show up here.")
                    )
                } else {
                    List {
                        ForEach(results) { record in
                            NavigationLink(value: record) {
                                row(for: record)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                }
            }
            .navigationTitle("History")
            .searchable(text: $query, prompt: "Search address or transcript")
            .navigationDestination(for: SessionRecord.self) { record in
                SessionDetailView(record: record)
            }
        }
    }

    private func row(for record: SessionRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.displayTitle)
                .font(.headline)
            if record.analysisStatus.needsAnalysis {
                AnalysisStatusBadge(status: record.analysisStatus)
                    .padding(.top, 1)
            } else {
                Text(record.crmSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            store.delete(results[index])
        }
    }
}
