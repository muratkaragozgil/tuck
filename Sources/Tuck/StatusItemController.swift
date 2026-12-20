import AppKit

/// The menu bar icon. A click opens the history; a right-click (or ⌃-click) opens the menu;
/// an ⌥-click pauses or resumes recording.
@MainActor
final class StatusItemController: NSObject {
    private unowned let app: AppController
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var visibility: NSKeyValueObservation?

    init(app: AppController) {
        self.app = app
        super.init()
        // The name lets macOS remember where the icon sits and whether it is shown; removalAllowed
        // lets the user ⌘-drag it out of the menu bar.
        item.autosaveName = "Tuck"
        item.behavior = .removalAllowed
        if let button = item.button {
            button.image = MenuBarIcon.image
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Tuck"
        }
        visibility = item.observe(\.isVisible, options: [.initial, .new]) { [weak app] item, _ in
            let visible = item.isVisible
            DispatchQueue.main.async { MainActor.assumeIsolated { app?.status.menuBarIconVisible = visible } }
        }
        refresh()
    }

    /// Shows or hides the icon. With it hidden the shortcut still opens the history, and opening
    /// Tuck again brings up its settings.
    var isVisible: Bool {
        get { item.isVisible }
        set { item.isVisible = newValue }
    }

    func refresh() {
        item.button?.appearsDisabled = app.status.isPaused
        item.button?.toolTip = app.status.isPaused ? "Tuck: paused" : "Tuck"
    }

    @objc private func clicked() {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
        } else if event.modifierFlags.contains(.option) {
            app.togglePause()
        } else {
            app.togglePanelFromMenuBar()
        }
    }

    private func showMenu() {
        item.menu = buildMenu()
        item.button?.performClick(nil)
        item.menu = nil
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(entry("Open History   \(app.settings.hotKey.display)", #selector(openPanel)))
        menu.addItem(.separator())
        menu.addItem(entry(app.status.isPaused ? "Resume Capturing" : "Pause Capturing", #selector(togglePause)))
        let skip = entry("Ignore Next Copy", #selector(ignoreNext))
        skip.state = app.status.ignoreNext ? .on : .off
        menu.addItem(skip)
        menu.addItem(.separator())
        menu.addItem(entry("Clear History (Keeps Pinned)", #selector(clearHistory)))
        menu.addItem(entry("Erase Everything…", #selector(eraseEverything)))

        let problems = [app.status.storageProblem, app.status.hotKeyProblem].compactMap { $0 }
        if !problems.isEmpty {
            menu.addItem(.separator())
            for problem in problems {
                let warning = NSMenuItem(title: "⚠︎ " + problem, action: nil, keyEquivalent: "")
                warning.isEnabled = false
                menu.addItem(warning)
            }
        }
        if app.settings.pasteAutomatically && !Paster.hasPermission {
            menu.addItem(.separator())
            menu.addItem(entry("Allow Pasting…", #selector(grantPastePermission)))
        }

        menu.addItem(.separator())
        let settings = entry("Settings…", #selector(openSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let quit = entry("Quit Tuck", #selector(quit))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
        return menu
    }

    private func entry(_ title: String, _ action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    @objc private func openPanel() { app.togglePanel() }
    @objc private func togglePause() { app.togglePause() }
    @objc private func ignoreNext() { app.ignoreNextCopy() }
    @objc private func clearHistory() { app.clearHistory() }
    @objc private func openSettings() { app.openSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func grantPastePermission() {
        Paster.requestPermission()
        Paster.openAccessibilitySettings()
    }

    @objc private func eraseEverything() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Erase all history?"
        alert.informativeText = "Every entry, pinned ones included, is deleted and the encryption key is replaced. This can’t be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Erase Everything").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            app.eraseEverything()
        }
    }
}
