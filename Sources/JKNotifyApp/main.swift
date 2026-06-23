import AppKit

/// Menu-bar agent entry point. Built as an `NSApplication` (accessory policy = no Dock
/// icon) hosting a status item and a floating panel; SwiftUI is embedded via NSHostingView.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var statusController: StatusItemController!
    private var panelController: PanelController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        model = AppModel()
        panelController = PanelController(model: model)
        model.panel = panelController
        statusController = StatusItemController(model: model)
        model.start()
        panelController.show()
    }

    /// Menu-bar agents have no menu bar, but the main menu's key equivalents still drive
    /// the responder chain — without a standard Edit menu, ⌘A/⌘C/⌘V/⌘X/⌘Z don't reach text
    /// fields (the field editor only has emacs-style Ctrl bindings).
    private func installEditMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit jk-notify", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        NSApplication.shared.mainMenu = mainMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    @objc private func openSettings() {
        panelController?.show()
        model?.showSettings = true
    }
}

// Top-level code runs on the main thread; assert main-actor isolation so we can
// construct the @MainActor delegate. `delegate` stays retained across the blocking
// `run()` call, which is the app's whole lifetime.
MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)   // menu-bar only, no Dock icon
    application.run()
}
