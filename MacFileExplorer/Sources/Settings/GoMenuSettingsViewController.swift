import Cocoa

final class GoMenuSettingsViewController: SettingsPaneViewController {
    override var paneBackgroundColor: NSColor? { nil }
    override var usesAccentCheckboxes: Bool { false }

    override func buildContent() {
        addTitle("Go Menu Items")

        let descriptionLabel = addDescription("Choose which items appear in the Go menu. Home and Downloads are shown by default.")
        descriptionLabel.maximumNumberOfLines = 2
        descriptionLabel.lineBreakMode = .byWordWrapping

        addSpacer(10)

        // Add checkboxes for each Go menu item
        addCheckbox(title: "Home (⇧⌘H)", key: .showGoHome)
        addCheckbox(title: "Desktop (⇧⌘D)", key: .showGoDesktop)
        addCheckbox(title: "Documents (⇧⌘O)", key: .showGoDocuments)
        addCheckbox(title: "Downloads (⇧⌘L)", key: .showGoDownloads)
        addCheckbox(title: "Applications (⇧⌘A)", key: .showGoApplications)
        addCheckbox(title: "Utilities (⇧⌘U)", key: .showGoUtilities)
        addCheckbox(title: "Library", key: .showGoLibrary)
        addCheckbox(title: "Computer", key: .showGoComputer)
        addCheckbox(title: "AirDrop (⇧⌘R)", key: .showGoAirDrop)
        addCheckbox(title: "Network", key: .showGoNetwork)
        addCheckbox(title: "iCloud Drive (⇧⌘I)", key: .showGoiCloudDrive)
        addCheckbox(title: "Recent Items", key: .showGoRecent)

        addSpacer(10)

        addTitle("Network:")

        addCheckbox(title: "Connect to Server... (⌘K)", key: .showGoConnectToServer)

        // Note about restarting
        let noteLabel = addDescription("Note: Menu changes require relaunching the app to take effect.")
        noteLabel.maximumNumberOfLines = 2
        noteLabel.lineBreakMode = .byWordWrapping
    }
}
