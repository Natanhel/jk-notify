import AppKit
import SwiftUI
import Combine

/// The menu-bar presence: a single, stable **solid bell** (the app's identity) plus a small
/// corner **status dot**. The dot — not the whole glyph — carries state, so one failing job
/// tints a dot rather than turning the entire menu-bar icon into an alarm. Click opens the
/// SwiftUI dropdown popover.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let model: AppModel
    private var cancellable: AnyCancellable?

    /// The solid bell is a template image so the menu bar tints it for light/dark and click
    /// highlight; the colored status dot is a separate overlay layer (template can't hold color).
    private let bellImage: NSImage?
    private let statusDot = CALayer()
    private let dotDiameter: CGFloat = 6

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        bellImage = StatusItemController.renderBell()

        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        // No fixed contentSize — the hosting controller sizes the popover to the
        // SwiftUI content, so it stays compact and top-aligned (no centered gap).
        let hosting = NSHostingController(rootView: MenuView().environmentObject(model))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting

        if let button = statusItem.button {
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.imagePosition = .imageOnly
            button.image = bellImage
            button.wantsLayer = true
            statusDot.cornerRadius = dotDiameter / 2
            statusDot.masksToBounds = true
            statusDot.zPosition = 100          // above the bell glyph
            button.layer?.addSublayer(statusDot)
        }
        updateIcon()

        // Refresh the dot whenever model state changes (next runloop, so values are current).
        cancellable = model.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.updateIcon() }
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    /// The bell never changes; only the dot does. Worst state wins, but stays a small dot:
    /// failure (red) > unreachable (amber) > running (blue) > all-good (green). No jobs → no dot.
    private func updateIcon() {
        guard let button = statusItem.button else { return }
        if button.image !== bellImage { button.image = bellImage }
        button.title = ""

        let aggregate = model.aggregate
        let dotColor: NSColor?
        if aggregate.failed > 0 {
            dotColor = NSColor(Theme.fail)
        } else if aggregate.errored > 0 {
            dotColor = NSColor(Theme.error)
        } else if aggregate.running > 0 {
            dotColor = NSColor(Theme.running)
        } else if aggregate.total > 0 {
            dotColor = NSColor(Theme.success)
        } else {
            dotColor = nil
        }

        // Don't animate the dot's color/position changes — it should feel like an indicator
        // snapping to a new state, not a moving part competing for attention.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let dotColor {
            statusDot.isHidden = false
            statusDot.backgroundColor = dotColor.cgColor
            layoutDot(in: button)
        } else {
            statusDot.isHidden = true
        }
        CATransaction.commit()

        button.toolTip = tooltip(for: aggregate)
    }

    /// Place the dot at the bell's top-right, like a notification badge. The status button's
    /// backing layer is y-down (origin top-left), so a small y sits near the top edge.
    private func layoutDot(in button: NSStatusBarButton) {
        let bounds = button.bounds
        let buttonWidth = bounds.width > 1 ? bounds.width : 24
        let buttonHeight = bounds.height > 1 ? bounds.height : 22
        let glyphSize: CGFloat = 16
        let glyphLeft = (buttonWidth - glyphSize) / 2
        let glyphTop = (buttonHeight - glyphSize) / 2
        let dotCenterX = glyphLeft + glyphSize - 2.5
        let dotCenterY = glyphTop + 3.0
        statusDot.frame = CGRect(x: dotCenterX - dotDiameter / 2,
                                 y: dotCenterY - dotDiameter / 2,
                                 width: dotDiameter, height: dotDiameter)
    }

    private func tooltip(for aggregate: AppModel.Aggregate) -> String {
        var parts: [String] = []
        if aggregate.failed > 0 { parts.append("\(aggregate.failed) failing") }
        if aggregate.errored > 0 { parts.append("\(aggregate.errored) unreachable") }
        if aggregate.running > 0 { parts.append("\(aggregate.running) running") }
        if aggregate.succeeded > 0 { parts.append("\(aggregate.succeeded) passing") }
        return parts.isEmpty ? "jk-notify" : "jk-notify — " + parts.joined(separator: ", ")
    }

    /// Render the solid bell to a template NSImage for the menu bar.
    private static func renderBell() -> NSImage? {
        let renderer = ImageRenderer(content: JKIcon(kind: .bellSolid, size: 16, color: .black))
        renderer.scale = 2
        let image = renderer.nsImage
        image?.isTemplate = true
        return image
    }
}
