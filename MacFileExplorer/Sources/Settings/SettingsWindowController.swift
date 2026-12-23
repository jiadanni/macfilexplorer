import Cocoa

final class SettingsWindowController: NSWindowController {
    private var panel: SettingsPanelViewController?

    convenience init() {
        self.init(pending: PendingSettings())
    }

    convenience init(pending: PendingSettings) {
        let panel = SettingsPanelViewController(pending: pending, showsTransferButtons: true)
        let size = NSSize(width: 800, height: 650)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Preferences"
        window.minSize = NSSize(width: 600, height: 450)
        window.contentViewController = panel
        window.setContentSize(size)
        window.center()

        self.init(window: window)
        self.panel = panel
        panel.onClose = { [weak self] in self?.close() }
        // The window is reused, so the title bar's close button must drop staged edits like Cancel.
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func windowWillClose() {
        panel?.discardChanges()
    }
}
