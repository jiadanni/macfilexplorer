import Cocoa

final class AdvancedSettingsViewController: SettingsPaneViewController {
    private static let paneRange = 2...8

    private let transferPresenter: SettingsTransferPresenter
    private let maxPanesValueLabel = NSTextField(labelWithString: "")

    init(pending: PendingSettings, transferPresenter: SettingsTransferPresenter) {
        self.transferPresenter = transferPresenter
        super.init(pending: pending)
    }

    override func buildContent() {
        addTitle("Advanced Settings")

        addTitle("Status Bar:")

        addCheckbox(title: "Show Status Bar", key: .showStatusBar)

        addDescription("Display file information or free space in the status bar")

        addSpacer(20)

        // Maximum Panes section
        addTitle("Split Panes:")

        // Create horizontal stack for stepper and label
        let maxPanesRow = NSStackView()
        maxPanesRow.orientation = .horizontal
        maxPanesRow.spacing = 8
        maxPanesRow.alignment = .centerY
        maxPanesRow.translatesAutoresizingMaskIntoConstraints = false

        let maxPanesLabel = NSTextField(labelWithString: "Maximum number of panes:")
        maxPanesLabel.isEditable = false
        maxPanesLabel.isBordered = false
        maxPanesLabel.backgroundColor = .clear
        maxPanesRow.addArrangedSubview(maxPanesLabel)

        let storedValue = pending.int(for: .maximumPanes) ?? Self.paneRange.lowerBound
        let initialValue = min(max(storedValue, Self.paneRange.lowerBound), Self.paneRange.upperBound)

        maxPanesValueLabel.stringValue = "\(initialValue)"
        maxPanesValueLabel.isEditable = false
        maxPanesValueLabel.isBordered = false
        maxPanesValueLabel.backgroundColor = .clear
        maxPanesValueLabel.alignment = .right
        maxPanesValueLabel.translatesAutoresizingMaskIntoConstraints = false
        maxPanesValueLabel.widthAnchor.constraint(equalToConstant: 30).isActive = true
        maxPanesRow.addArrangedSubview(maxPanesValueLabel)

        let maxPanesStepper = NSStepper()
        maxPanesStepper.minValue = Double(Self.paneRange.lowerBound)
        maxPanesStepper.maxValue = Double(Self.paneRange.upperBound)
        maxPanesStepper.integerValue = initialValue
        maxPanesStepper.target = self
        maxPanesStepper.action = #selector(maxPanesStepperChanged(_:))
        maxPanesRow.addArrangedSubview(maxPanesStepper)

        stackView.addArrangedSubview(maxPanesRow)

        let maxPanesDescription = addDescription("Maximum number of split panes allowed (2-8). Default is 2.")
        maxPanesDescription.maximumNumberOfLines = 2
        maxPanesDescription.lineBreakMode = .byWordWrapping

        addSpacer(20)

        // Folder Size Display section
        addTitle("List View:")

        addCheckbox(title: "Calculate and display folder sizes", key: .showFolderSizes)

        // Warning label
        let warningLabel = NSTextField(labelWithString: "⚠️ Warning: Calculating folder sizes may impact performance, especially for folders with many items. Sizes are estimates and may not be up-to-date if folder contents change.")
        warningLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        warningLabel.textColor = .systemOrange
        warningLabel.maximumNumberOfLines = 0
        warningLabel.lineBreakMode = .byWordWrapping
        warningLabel.preferredMaxLayoutWidth = 450
        stackView.addArrangedSubview(warningLabel)

        addSpacer(20)

        // Settings Export/Import section
        addTitle("Settings Export/Import:")

        addDescription("Backup and restore your preferences")

        // Export button
        addButton("Export Settings...", action: #selector(exportSettings(_:)))

        // Import button
        addButton("Import Settings...", action: #selector(importSettings(_:)))

        addSpacer(10)

        // Reset button
        addButton("Reset All Settings to Defaults", action: #selector(resetSettings(_:)))
    }

    @objc func maxPanesStepperChanged(_ sender: NSStepper) {
        pending.setValue(sender.integerValue, forKey: UserDefaults.Keys.maximumPanes.rawValue)
        maxPanesValueLabel.stringValue = "\(sender.integerValue)"
    }

    // Import and reset rebuild this pane, so run them after the clicked button has finished tracking.
    // A run loop block (unlike the main queue) keeps main-queue work flowing while an alert is open.

    @objc private func exportSettings(_ sender: NSButton) {
        transferPresenter.presentExport()
    }

    @objc private func importSettings(_ sender: NSButton) {
        RunLoop.main.perform { [transferPresenter] in transferPresenter.presentImport() }
    }

    @objc private func resetSettings(_ sender: NSButton) {
        RunLoop.main.perform { [transferPresenter] in transferPresenter.presentReset() }
    }
}
