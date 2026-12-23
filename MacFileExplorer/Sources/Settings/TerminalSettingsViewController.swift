import Cocoa

final class TerminalSettingsViewController: SettingsPaneViewController {
    override var layout: Layout { .scrolling }

    override func buildContent() {
        addTitle("Terminal:")

        addCheckbox(title: "Open by default", key: .openTerminalByDefault)

        addDescription("Show the terminal panel by default when opening windows")

        addCheckbox(title: "Show \"Open in Terminal\" toolbar button", key: .showOpenTerminalButton)

        addDescription("Display a toolbar button to open the current folder in Terminal.app")

        addSpacer(10)

        // Configuration section
        addTitle("Configuration:")

        // Edit config button
        addButton("Edit Terminal Configuration…", action: #selector(editTerminalConfig(_:)))

        // Config description
        let configDescriptionLabel = addDescription("Opens the terminal's .zshrc file in your default editor. Changes take effect on next terminal launch.")
        configDescriptionLabel.maximumNumberOfLines = 2
        configDescriptionLabel.preferredMaxLayoutWidth = 300
    }

    @objc private func editTerminalConfig(_ sender: NSButton) {
        guard let configPath = TerminalViewController.terminalConfigFilePath() else {
            let alert = NSAlert()
            alert.messageText = "Configuration Not Found"
            alert.informativeText = "Could not locate the terminal configuration file. Try opening the built-in terminal first to generate the default configuration."
            alert.alertStyle = .warning
            alert.runModal()
            return
        }

        // Create the config file if it doesn't exist by ensuring the directory setup runs
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: configPath.path) {
            // The file will be created when the terminal is first opened
            // For now, show a helpful message
            let alert = NSAlert()
            alert.messageText = "Configuration Not Generated Yet"
            alert.informativeText = "The terminal configuration file will be created when you first open the built-in terminal. Open the terminal once, then come back here to edit the configuration."
            alert.alertStyle = .informational
            alert.runModal()
            return
        }

        // Open the config file in the default editor
        NSWorkspace.shared.open(configPath)
    }
}
