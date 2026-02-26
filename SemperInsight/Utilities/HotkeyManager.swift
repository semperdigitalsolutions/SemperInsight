import AppKit
import Carbon.HIToolbox

@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()

    var onToggleListening: (() -> Void)?
    var onToggleOverlay: (() -> Void)?

    private var globalMonitor: Any?
    private var localMonitor: Any?

    private init() {}

    func start() {
        // Global monitor for when app is not focused
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleKeyEvent(event)
            }
        }

        // Local monitor for when app is focused
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyEvent(event)
            return event
        }

        Log.general.info("Hotkey manager started")
    }

    func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        Log.general.info("Hotkey manager stopped")
    }

    private func handleKeyEvent(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Cmd+Shift+I — Toggle listening
        if modifiers == [.command, .shift] && event.keyCode == kVK_ANSI_I {
            onToggleListening?()
        }

        // Cmd+Shift+O — Toggle overlay
        if modifiers == [.command, .shift] && event.keyCode == kVK_ANSI_O {
            onToggleOverlay?()
        }
    }
}
