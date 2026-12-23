import Cocoa

final class ContextMenuSettingsViewController: SettingsPaneViewController {
    override var layout: Layout { .scrolling }
    override var usesAccentCheckboxes: Bool { false }

    override func buildContent() {
        addTitle("Context Menu:")

        addCheckbox(title: "Show hotkeys in context menu", key: .showContextMenuHotkeys)

        addSpacer(10)

        addTitle("Toggle options on/off:")

        addDescription("Hide specific menu items from the context menu:")

        addCheckbox(title: "Hide 'Open With...'", key: .hideOpenWith)
        addCheckbox(title: "Hide 'Get Info'", key: .hideGetInfo)
        addCheckbox(title: "Hide 'Copy'", key: .hideCopy)
        addCheckbox(title: "Hide 'Cut'", key: .hideCut)
        addCheckbox(title: "Hide 'Paste'", key: .hidePaste)
        addCheckbox(title: "Hide 'Rename'", key: .hideRename)
        addCheckbox(title: "Hide 'Move to Trash'", key: .hideMoveToTrash)
        addCheckbox(title: "Hide 'New Folder'", key: .hideNewFolder)
        addCheckbox(title: "Hide 'Show in Finder'", key: .hideShowInFinder)
    }
}
