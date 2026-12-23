import Cocoa

/// The complete Preferences UI (sections plus button bar), hosted by the window and the settings tab.
/// Each panel stages edits in its own `PendingSettings`, so closing one never affects another.
final class SettingsPanelViewController: NSViewController {
    let settingsViewController: SettingsViewController
    private(set) var buttonBar: SettingsButtonBar!
    /// Called when OK or Cancel should close the host.
    var onClose: () -> Void = {}

    private let pending: PendingSettings
    private let showsTransferButtons: Bool

    init(pending: PendingSettings, showsTransferButtons: Bool) {
        self.pending = pending
        self.showsTransferButtons = showsTransferButtons
        settingsViewController = SettingsViewController(pending: pending)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 650))

        addChild(settingsViewController)
        let settingsView = settingsViewController.view
        settingsView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(settingsView)

        let transfer = settingsViewController.transferPresenter
        buttonBar = SettingsButtonBar(pending: pending, actions: SettingsButtonBar.Actions(
            reset: { transfer.presentReset() },
            importSettings: showsTransferButtons ? { transfer.presentImport() } : nil,
            exportSettings: showsTransferButtons ? { transfer.presentExport() } : nil,
            cancel: { [weak self] in
                self?.discardChanges()
                self?.onClose()
            },
            apply: { [weak self] in self?.pending.applyChanges() },
            confirm: { [weak self] in
                self?.pending.applyChanges()
                self?.onClose()
            }
        ))
        view.addSubview(buttonBar)

        NSLayoutConstraint.activate([
            settingsView.topAnchor.constraint(equalTo: view.topAnchor),
            settingsView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            settingsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            settingsView.bottomAnchor.constraint(equalTo: buttonBar.topAnchor),

            buttonBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            buttonBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            buttonBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    /// Drops staged edits and shows the stored values again.
    func discardChanges() {
        guard pending.hasChanges() else { return }
        pending.cancelChanges()
        settingsViewController.reloadCurrentSection()
    }
}
