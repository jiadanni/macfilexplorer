import Cocoa

/// The bar under Preferences, shared by the window and the settings tab.
/// Apply is enabled exactly while `pending` holds staged changes.
final class SettingsButtonBar: NSView {
    struct Actions {
        var reset: () -> Void
        /// `nil` hides the button.
        var importSettings: (() -> Void)?
        var exportSettings: (() -> Void)?
        var cancel: () -> Void
        var apply: () -> Void
        var confirm: () -> Void
    }

    private let actions: Actions
    private let pending: PendingSettings
    private(set) lazy var applyButton = makeButton("Apply", action: #selector(applyClicked))

    init(pending: PendingSettings, actions: Actions) {
        self.pending = pending
        self.actions = actions
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        setupButtons()
        updateApplyButton()
        NotificationCenter.default.addObserver(self, selector: #selector(updateApplyButton), name: .pendingSettingsDidChange, object: pending)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupButtons() {
        let separator = NSBox()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.boxType = .separator
        addSubview(separator)

        let resetButton = makeButton("Reset to Defaults", minWidth: 120, action: #selector(resetClicked))
        let cancelButton = makeButton("Cancel", keyEquivalent: "\u{1b}", action: #selector(cancelClicked))
        let okButton = makeButton("OK", keyEquivalent: "\r", action: #selector(confirmClicked))

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 60),

            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),

            resetButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            okButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            applyButton.trailingAnchor.constraint(equalTo: okButton.leadingAnchor, constant: -12),
            cancelButton.trailingAnchor.constraint(equalTo: applyButton.leadingAnchor, constant: -12)
        ])

        var previous = resetButton
        if actions.importSettings != nil {
            previous = addButton("Import...", after: previous, action: #selector(importClicked))
        }
        if actions.exportSettings != nil {
            previous = addButton("Export...", after: previous, action: #selector(exportClicked))
        }
    }

    private func addButton(_ title: String, after previous: NSButton, action: Selector) -> NSButton {
        let button = makeButton(title, action: action)
        button.leadingAnchor.constraint(equalTo: previous.trailingAnchor, constant: 12).isActive = true
        return button
    }

    private func makeButton(_ title: String, minWidth: CGFloat = 80, keyEquivalent: String = "", action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.keyEquivalent = keyEquivalent
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth)
        ])
        return button
    }

    @objc private func updateApplyButton() {
        applyButton.isEnabled = pending.hasChanges()
    }

    @objc private func resetClicked() { actions.reset() }
    @objc private func importClicked() { actions.importSettings?() }
    @objc private func exportClicked() { actions.exportSettings?() }
    @objc private func cancelClicked() { actions.cancel() }
    @objc private func applyClicked() { actions.apply() }
    @objc private func confirmClicked() { actions.confirm() }
}
