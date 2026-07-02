import SwiftUI

/// Presentation helpers for a record's `AnalysisStatus`, shared by the result,
/// history, and detail screens so the language and colors stay consistent.
extension AnalysisStatus {
    var label: String {
        switch self {
        case .complete: return "Analyzed"
        case .pending: return "Waiting to sync"
        case .lowConfidence: return "Low audio quality"
        case .failed: return "Analysis failed"
        }
    }

    var symbol: String {
        switch self {
        case .complete: return "checkmark.seal.fill"
        case .pending: return "arrow.triangle.2.circlepath"
        case .lowConfidence: return "waveform.badge.exclamationmark"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .complete: return .green
        case .pending: return .orange
        case .lowConfidence: return .yellow
        case .failed: return .red
        }
    }

    /// Label for the button that (re)runs analysis, per status.
    var retryActionTitle: String {
        switch self {
        case .lowConfidence: return "Analyze anyway"
        case .pending, .failed: return "Retry analysis"
        case .complete: return "Re-analyze"
        }
    }

    /// One-line explanation shown on the result / detail screens.
    var explanation: String {
        switch self {
        case .complete:
            return ""
        case .pending:
            return "You were offline, so coaching and the CRM note haven't been generated yet. This runs automatically when you're back online."
        case .lowConfidence:
            return "The transcript came back garbled, so analysis was held back to avoid a poor summary. Consider re-recording, or analyze anyway."
        case .failed:
            return "The AI step couldn't complete — usually a missing/invalid API key or a blocked request. Fix it in Settings, then retry."
        }
    }
}

/// Small colored pill for list rows and headers.
struct AnalysisStatusBadge: View {
    let status: AnalysisStatus

    var body: some View {
        Label(status.label, systemImage: status.symbol)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(status.tint.opacity(0.15), in: Capsule())
            .foregroundStyle(status.tint)
    }
}

/// Banner shown above results when a record still needs analysis, with a button
/// to run it. `isAnalyzing` drives the in-flight spinner.
struct PendingAnalysisBanner: View {
    let status: AnalysisStatus
    let isAnalyzing: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(status.label, systemImage: status.symbol)
                .font(.headline)
                .foregroundStyle(status.tint)

            Text(status.explanation)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: action) {
                HStack {
                    if isAnalyzing {
                        ProgressView()
                        Text("Analyzing…")
                    } else {
                        Image(systemName: "sparkles")
                        Text(status.retryActionTitle)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(status.tint)
            .disabled(isAnalyzing)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(status.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}
