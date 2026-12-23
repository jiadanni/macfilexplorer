import Cocoa

final class GeneralSettingsViewController: SettingsPaneViewController {
    override var layout: Layout { .scrolling }
    override var topInset: CGFloat { 0 }

    private let startupPathLabel = NSTextField(labelWithString: "")

    override func buildContent() {
        addStartupFolderSettings()
        addFileExtensionSettings()
        addSelectionSettings()
        addDefaultViewAndSortSettings()
    }

    private func addStartupFolderSettings() {
        addTitle("Startup Location:")

        // Create horizontal container for path display and buttons
        let pathContainer = NSView()
        pathContainer.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(pathContainer)

        // Current path label
        let pathLabel = startupPathLabel
        updateStartupPathLabel()
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        pathLabel.textColor = .secondaryLabelColor
        pathLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathContainer.addSubview(pathLabel)

        // Change button
        let changeButton = NSButton(title: "Choose Folder...", target: self, action: #selector(chooseStartupFolder(_:)))
        changeButton.translatesAutoresizingMaskIntoConstraints = false
        changeButton.bezelStyle = .rounded
        pathContainer.addSubview(changeButton)

        // Reset to Start Page button
        let resetButton = NSButton(title: "Use Start Page", target: self, action: #selector(resetStartupFolder(_:)))
        resetButton.translatesAutoresizingMaskIntoConstraints = false
        resetButton.bezelStyle = .rounded
        pathContainer.addSubview(resetButton)

        NSLayoutConstraint.activate([
            pathContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 30),

            pathLabel.leadingAnchor.constraint(equalTo: pathContainer.leadingAnchor),
            pathLabel.centerYAnchor.constraint(equalTo: pathContainer.centerYAnchor),
            pathLabel.trailingAnchor.constraint(equalTo: changeButton.leadingAnchor, constant: -12),

            resetButton.trailingAnchor.constraint(equalTo: pathContainer.trailingAnchor),
            resetButton.centerYAnchor.constraint(equalTo: pathContainer.centerYAnchor),
            resetButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),

            changeButton.trailingAnchor.constraint(equalTo: resetButton.leadingAnchor, constant: -8),
            changeButton.centerYAnchor.constraint(equalTo: pathContainer.centerYAnchor),
            changeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 130)
        ])

        addDescription("Choose what opens when the app launches: Start Page or a specific folder", wrapWidth: 400)

        addSpacer(20)
    }

    private func updateStartupPathLabel() {
        startupPathLabel.stringValue = pending.string(for: .startupFolder) ?? "Start Page (default)"
    }

    @objc private func chooseStartupFolder(_ sender: Any) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.allowsMultipleSelection = false
        openPanel.canCreateDirectories = false

        // Set initial directory to a safe location to avoid permission dialogs
        // Only navigate to existing path if user explicitly wants to
        openPanel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())

        openPanel.begin { [weak self] response in
            guard response == .OK, let url = openPanel.url else { return }
            self?.stageStartupFolder(url.path)
        }
    }

    @objc func resetStartupFolder(_ sender: Any) {
        stageStartupFolder(nil)
    }

    /// Stages a launch folder, or its removal (`nil`), which brings the Start Page back.
    private func stageStartupFolder(_ path: String?) {
        pending.setValue(path, forKey: UserDefaults.Keys.startupFolder.rawValue)
        pending.setValue(path == nil, forKey: UserDefaults.Keys.showStartOnLaunch.rawValue)
        updateStartupPathLabel()
    }

    private func addFileExtensionSettings() {
        addTitle("File Extensions:")

        addCheckbox(title: "Show all file extensions", key: .showFileExtensions)

        addDescription("Display file extensions for all files (requires reload)", wrapWidth: 400)

        addSpacer(10)

        addCheckbox(title: "Warn on extension change", key: .warnOnExtensionChange)

        addDescription("Display a warning when changing a file's extension", wrapWidth: 400)
    }

    private func addSelectionSettings() {
        addSpacer(20)

        addTitle("File Selection:")

        addCheckbox(title: "Use checkboxes to select files (Easy Select)", key: .enableEasySelect)

        addDescription("Show checkboxes next to files and folders for easier selection", wrapWidth: 400)
    }

    private func addDefaultViewAndSortSettings() {
        addSpacer(20)

        addTitle("Defaults:")

        addPopup(label: "Default View Mode:", titles: Self.viewModes.map(\.title), selected: selectedViewModeIndex, action: #selector(defaultViewModeChanged(_:)))
        addPopup(label: "Default Sort Column:", titles: Self.sortColumns.map(\.title), selected: selectedSortColumnIndex, action: #selector(defaultSortColumnChanged(_:)))
        addCheckbox(title: "Sort Ascending by Default", key: .defaultSortAscending)
    }

    /// Popup rows and the values they store.
    private static let viewModes: [(title: String, value: String)] = [
        ("List", "list"), ("Icons", "icons"), ("Columns", "columns"), ("Windows List", "windowsList")
    ]
    private static let sortColumns: [(title: String, value: String)] = [
        ("Name", AppConfig.ColumnID.name), ("Size", AppConfig.ColumnID.size),
        ("Date Modified", AppConfig.ColumnID.dateModified), ("Date Created", AppConfig.ColumnID.dateCreated),
        ("Type", AppConfig.ColumnID.type)
    ]

    private var selectedViewModeIndex: Int {
        // The store also holds other spellings (`ViewMode.rawValue`), so compare parsed modes.
        let mode = pending.string(for: .defaultViewMode).flatMap(SettingsStore.viewMode(fromStored:)) ?? .list
        return Self.viewModes.firstIndex { SettingsStore.viewMode(fromStored: $0.value) == mode } ?? 0
    }

    private var selectedSortColumnIndex: Int {
        let column = pending.string(for: .defaultSortColumn)
        return Self.sortColumns.firstIndex { $0.value == column } ?? 0
    }

    private func addPopup(label text: String, titles: [String], selected index: Int, action: Selector) {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        stackView.addArrangedSubview(label)

        let popup = AccentPopUpButton()
        popup.addItems(withTitles: titles)
        popup.selectItem(at: index)
        popup.target = self
        popup.action = action
        stackView.addArrangedSubview(popup)
    }

    @objc private func defaultViewModeChanged(_ sender: NSPopUpButton) {
        guard let mode = Self.viewModes.safe(at: sender.indexOfSelectedItem) else { return }
        pending.setValue(mode.value, forKey: UserDefaults.Keys.defaultViewMode.rawValue)
    }

    @objc private func defaultSortColumnChanged(_ sender: NSPopUpButton) {
        guard let column = Self.sortColumns.safe(at: sender.indexOfSelectedItem) else { return }
        pending.setValue(column.value, forKey: UserDefaults.Keys.defaultSortColumn.rawValue)
    }
}
