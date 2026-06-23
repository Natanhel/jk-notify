import AppKit
import SwiftUI

/// The floating "Always On" window: an `NSPanel` that can sit above every other
/// app's windows and never steals focus (`.nonactivatingPanel`). Hosts the SwiftUI
/// `PanelView`.
@MainActor
final class PanelController {
    private let panel: NSPanel
    private let model: AppModel
    private var lastContentHeight: CGFloat = 0

    init(model: AppModel) {
        self.model = model
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 420),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Freely resizable: min height ≈ half a job row (collapse to a peek); no max.
        panel.minSize = NSSize(width: 280, height: 28)
        panel.contentMinSize = NSSize(width: 280, height: 28)
        panel.isReleasedWhenClosed = false
        panel.title = "jk-notify"
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = NSColor(red: 0x16 / 255, green: 0x17 / 255, blue: 0x1C / 255, alpha: 1)
        // No traffic lights — the custom title bar owns the chrome.
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true

        let hosting = NSHostingView(rootView: PanelView().environmentObject(model))
        // Don't let SwiftUI's content drive the window size — the user owns it.
        hosting.sizingOptions = []
        panel.contentView = hosting
        panel.setFrameAutosaveName("JKNotifyPanel")
    }

    /// Pin above all apps, or drop back to a normal level.
    func setAlwaysOnTop(_ on: Bool) {
        panel.level = on ? .floating : .normal
    }

    /// Window opacity (0.3...1.0), from settings. `animated` fades smoothly — used by
    /// the opaque-on-hover behavior so the panel doesn't snap between alpha values.
    func setOpacity(_ opacity: Double, animated: Bool = false) {
        let targetAlpha = CGFloat(min(max(opacity, 0.3), 1.0))
        guard animated else { panel.alphaValue = targetAlpha; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = targetAlpha
        }
    }

    /// Drive the window height from the content (the number of watched jobs):
    /// the window can never be taller than its content, and auto-fits as jobs are
    /// added/removed — but a manual shrink is preserved (the user can make it shorter).
    func updateContentHeight(_ raw: CGFloat) {
        let content = max(28, raw)
        let current = panel.frame.height
        // "At full" means the user hasn't dragged it shorter than the content.
        let wasAtFull = current >= lastContentHeight - 2
        lastContentHeight = content

        panel.maxSize = NSSize(width: 100_000, height: content)
        let target = wasAtFull ? content : min(current, content)
        guard abs(target - current) > 0.5 else { return }

        var frame = panel.frame
        let topEdge = frame.maxY            // grow/shrink downward, keep the title bar fixed
        frame.size.height = target
        frame.origin.y = topEdge - target
        panel.setFrame(frame, display: true, animate: false)
    }

    func show() {
        positionTopRightIfUnplaced()
        panel.orderFrontRegardless()
    }

    func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { show() }
    }

    /// Bring the panel forward when a watched job finishes.
    func surface() {
        panel.orderFrontRegardless()
    }

    private func positionTopRightIfUnplaced() {
        guard panel.frame.origin == .zero, let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let inset: CGFloat = 16
        let origin = NSPoint(x: visible.maxX - panel.frame.width - inset,
                             y: visible.maxY - panel.frame.height - inset)
        panel.setFrameOrigin(origin)
    }
}
