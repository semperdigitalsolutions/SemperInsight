import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    let onToggleOverlay: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            // Status header
            HStack {
                Image(systemName: appState.sessionState.isActive
                    ? appState.activeSessionType.iconName
                    : appState.sessionState.iconName)
                    .foregroundStyle(statusColor)
                    .symbolEffect(.pulse, isActive: appState.sessionState.isActive)

                Text(appState.sessionState.statusText)
                    .font(.system(size: 13, weight: .medium))

                Spacer()

                if appState.sessionState.isActive, let start = appState.sessionStartTime {
                    Text(start, style: .timer)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            // Session type picker (only when idle)
            if !appState.sessionState.isActive {
                Picker("Mode", selection: Bindable(appState.configuration).sessionTypeRaw) {
                    ForEach(SessionType.allCases) { type in
                        Label(type.displayName, systemImage: type.iconName)
                            .tag(type.rawValue)
                    }
                }
                .pickerStyle(.menu)
            }

            // Error banner
            if let error = appState.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            // Start/Stop button
            Button {
                Task {
                    if appState.sessionState.isActive {
                        await appState.stopSession()
                    } else {
                        await appState.startSession()
                    }
                }
            } label: {
                HStack {
                    Image(systemName: appState.sessionState.isActive ? "stop.fill" : "play.fill")
                    Text(appState.sessionState.isActive
                        ? "Stop \(appState.activeSessionType.sessionLabel)"
                        : "Start \(appState.configuration.sessionType.sessionLabel)")
                        .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(appState.sessionState.isActive ? .red : .green)

            Divider()

            // Quick actions
            Button {
                onToggleOverlay()
            } label: {
                Label(
                    appState.isOverlayVisible ? "Hide Overlay" : "Show Overlay",
                    systemImage: appState.isOverlayVisible ? "eye.slash" : "eye"
                )
            }

            SettingsLink {
                Label("Settings...", systemImage: "gear")
            }
            .keyboardShortcut(",", modifiers: .command)

            Divider()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit Semper Insight", systemImage: "power")
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(12)
        .frame(width: 280)
    }

    private var statusColor: Color {
        switch appState.sessionState {
        case .idle: .gray
        case .listening: .green
        case .transcribing: .blue
        case .analyzing: .orange
        case .streaming: .purple
        }
    }
}
