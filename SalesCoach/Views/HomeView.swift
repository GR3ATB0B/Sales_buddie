import SwiftUI

/// The home screen: one big status indicator, nothing competing for attention.
/// Built for glanceability — a rep should read state at arm's length.
struct HomeView: View {
    @EnvironmentObject private var coordinator: RecordingCoordinator
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()
                statusIndicator
                statusLabel
                Spacer()
                hint
            }
            .padding()
            .navigationTitle("Sales Coach")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: doneBinding) {
                if case .done(let record) = coordinator.state {
                    ResultView(record: record) { coordinator.reset() }
                }
            }
            .alert("Something went wrong", isPresented: errorBinding) {
                Button("OK") { coordinator.reset() }
            } message: {
                if case .error(let message) = coordinator.state {
                    Text(message)
                }
            }
        }
    }

    // MARK: - Pieces

    private var statusIndicator: some View {
        ZStack {
            Circle()
                .fill(indicatorColor.opacity(0.15))
                .frame(width: 220, height: 220)
            Circle()
                .fill(indicatorColor.opacity(0.25))
                .frame(width: 160, height: 160)
            if case .processing = coordinator.state {
                ProgressView()
                    .scaleEffect(2)
            } else {
                Image(systemName: indicatorSymbol)
                    .font(.system(size: 72, weight: .semibold))
                    .foregroundStyle(indicatorColor)
            }
        }
        .animation(.easeInOut, value: coordinator.state)
    }

    private var statusLabel: some View {
        Text(statusText)
            .font(.title2.weight(.semibold))
            .foregroundStyle(.primary)
    }

    private var hint: some View {
        Text("Trigger recording from your Action Button or Back Tap Shortcut. One trigger starts, one stops.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
    }

    // MARK: - State → visuals

    private var indicatorColor: Color {
        switch coordinator.state {
        case .idle: return .blue
        case .armed: return .orange
        case .recording: return .red
        case .processing: return .purple
        case .done: return .green
        case .error: return .red
        }
    }

    private var indicatorSymbol: String {
        switch coordinator.state {
        case .idle: return "mic"
        case .armed: return "exclamationmark.circle"
        case .recording: return "waveform"
        case .processing: return "gearshape.2"
        case .done: return "checkmark"
        case .error: return "exclamationmark.triangle"
        }
    }

    private var statusText: String {
        switch coordinator.state {
        case .idle: return "Idle"
        case .armed: return "Confirming…"
        case .recording: return "Recording"
        case .processing: return "Processing"
        case .done: return "Done"
        case .error: return "Error"
        }
    }

    // MARK: - Bindings for sheets/alerts

    private var doneBinding: Binding<Bool> {
        Binding(
            get: { if case .done = coordinator.state { return true }; return false },
            set: { if !$0 { coordinator.reset() } }
        )
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { if case .error = coordinator.state { return true }; return false },
            set: { if !$0 { coordinator.reset() } }
        )
    }
}
