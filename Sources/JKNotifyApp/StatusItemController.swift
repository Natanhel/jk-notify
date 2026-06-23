import AppKit
import SwiftUI
import Combine

/// The menu-bar presence: a status item whose icon reflects the worst current
/// state (the design's cascade), and whose click opens the SwiftUI dropdown popover.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let model: AppModel
    private var cancellable: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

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
            button.imagePosition = .imageLeading
        }
        updateIcon()

        // Refresh the icon whenever model state changes (next runloop, so values are current).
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

    /// Worst-state cascade: error > failure > running > idle/ok — using the mock icon set.
    private func updateIcon() {
        let aggregate = model.aggregate
        let kind: JKIconKind
        let color: Color
        let template: Bool   // template = monochrome, tinted by the menu bar (neutral states)
        if aggregate.errored > 0 {
            kind = .err; color = Theme.error; template = false
        } else if aggregate.failed > 0 {
            kind = .fail; color = Theme.fail; template = false
        } else if aggregate.running > 0 {
            kind = .run; color = .primary; template = true
        } else if aggregate.total > 0 {
            kind = .check; color = .primary; template = true
        } else {
            kind = .bell; color = .primary; template = true
        }

        guard let button = statusItem.button else { return }
        button.image = renderIcon(kind, color: color, template: template)
        button.title = aggregate.failed > 0 ? " \(aggregate.failed)" : ""
    }

    /// Render a mock JKIcon to an NSImage for the menu bar.
    private func renderIcon(_ kind: JKIconKind, color: Color, template: Bool) -> NSImage? {
        let renderer = ImageRenderer(content:
            JKIcon(kind: kind, size: 16, color: template ? .black : color))
        renderer.scale = 2
        let image = renderer.nsImage
        image?.isTemplate = template
        return image
    }
}
