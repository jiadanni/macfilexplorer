import Cocoa

final class ToolbarSettingsViewController: SettingsPaneViewController {
    override var usesAccentCheckboxes: Bool { false }

    override func buildContent() {
        addTitle("Toolbar:")

        addDescription("Customize which buttons appear in the toolbar:")

        addSpacer(10)

        addCheckbox(title: "Show Back/Forward navigation buttons", key: .showBackForwardButtons)
        addCheckbox(title: "Show View Mode button", key: .showViewModeButton)
        addCheckbox(title: "Show Hidden Files toggle button", key: .showHiddenFilesButton)
        addCheckbox(title: "Show Split Pane buttons", key: .showSplitButtons)
        addCheckbox(title: "Show Preview Pane button", key: .showPreviewPaneButton)
        addCheckbox(title: "Show New Folder button", key: .showNewFolderButton)
        addCheckbox(title: "Show Sort button", key: .showSortButton)

        addSpacer(10)

        let noteLabel = addDescription("Note: Changes will take effect after restarting the application or opening a new window.")
        noteLabel.maximumNumberOfLines = 0
        noteLabel.preferredMaxLayoutWidth = 400
    }
}
