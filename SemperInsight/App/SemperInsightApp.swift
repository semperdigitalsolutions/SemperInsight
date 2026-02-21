import SwiftUI
import AppKit

@main
struct SemperInsightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var appState = AppState()
    @State private var overlayController = OverlayWindowController()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(
                appState: appState,
                onToggleOverlay: { toggleOverlay() }
            )
            .onAppear { setupHotkeys() }
        } label: {
            Image(systemName: appState.sessionState.isActive
                ? appState.activeSessionType.iconName
                : appState.sessionState.iconName)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }

    @MainActor
    private func setupHotkeys() {
        let hotkeys = HotkeyManager.shared
        guard hotkeys.onToggleListening == nil else { return }
        let state = appState
        hotkeys.onToggleListening = {
            Task { @MainActor in
                if state.sessionState.isActive {
                    await state.stopSession()
                } else {
                    await state.startSession()
                }
            }
        }
        hotkeys.onToggleOverlay = {
            Task { @MainActor in
                toggleOverlay()
            }
        }
        hotkeys.start()
    }

    @MainActor
    private func toggleOverlay() {
        if overlayController.isVisible {
            overlayController.hideOverlay()
            appState.isOverlayVisible = false
        } else {
            let content = OverlayContentView(appState: appState)
            overlayController.showOverlay(with: content)
            overlayController.updateOpacity(Configuration.shared.overlayOpacity)
            appState.isOverlayVisible = true
        }
    }
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !Configuration.shared.hasCompletedOnboarding {
            showOnboardingWindow()
        }
    }

    private func showOnboardingWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 450),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Semper Insight"
        window.center()

        let appState = AppState()
        window.contentView = NSHostingView(
            rootView: OnboardingView(appState: appState) { [weak self] in
                self?.onboardingWindow?.close()
                self?.onboardingWindow = nil
            }
        )
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.onboardingWindow = window
    }
}
