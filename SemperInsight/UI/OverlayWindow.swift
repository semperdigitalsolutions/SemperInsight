import AppKit
import SwiftUI

/// Custom NSPanel that floats above all windows and is excluded from screen capture
class OverlayPanel: NSPanel {
    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing bufferingType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        isMovableByWindowBackground = true
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        backgroundColor = NSColor(red: 0.102, green: 0.102, blue: 0.180, alpha: 0.9) // #1A1A2E
        isOpaque = false
        hasShadow = true

        // Stay visible across all Spaces and in full-screen
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // CRITICAL: Exclude from screen capture to prevent feedback loops
        sharingType = .none

        // Set default size and position
        setContentSize(NSSize(width: 1100, height: 600))
        minSize = NSSize(width: 900, height: 400)
        center()

        // Enable window corner radius
        if let contentView {
            contentView.wantsLayer = true
            contentView.layer?.cornerRadius = 12
            contentView.layer?.masksToBounds = true
        }
    }

    // Allow the panel to become key without activating the app
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Manages the overlay window lifecycle
@MainActor
class OverlayWindowController {
    private var panel: OverlayPanel?

    var windowID: CGWindowID? {
        guard let panel else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func showOverlay(with content: some View) {
        if panel == nil {
            let newPanel = OverlayPanel(
                contentRect: NSRect(x: 0, y: 0, width: 1100, height: 600),
                styleMask: [],
                backing: .buffered,
                defer: false
            )
            // Create hosting view once — reuse on subsequent shows so
            // the SwiftUI observation tracking stays connected.
            newPanel.contentView = NSHostingView(rootView: content)
            panel = newPanel
        }

        guard let panel else { return }
        panel.orderFrontRegardless()

        Log.ui.info("Overlay window shown")
    }

    func hideOverlay() {
        panel?.orderOut(nil)
        Log.ui.info("Overlay window hidden")
    }

    func toggleOverlay(with content: some View) {
        if isVisible {
            hideOverlay()
        } else {
            showOverlay(with: content)
        }
    }

    func updateOpacity(_ opacity: Double) {
        panel?.alphaValue = opacity
    }

    func close() {
        panel?.close()
        panel = nil
    }
}
