import Cocoa

final class FileOperationsSettingsViewController: SettingsPaneViewController {
    override var layout: Layout { .scrolling }

    override func buildContent() {
        addTitle("File Operations:", size: NSFont.systemFontSize + 2)

        // Auto-rename setting
        addCheckbox(title: "Auto-rename on file conflict", key: .autoRenameOnConflict)

        addDescription("Automatically rename files when copying/moving to a location with an existing file of the same name", wrapWidth: 450)

        addSpacer(15)

        // Delete key setting
        addCheckbox(title: "Delete files with Backspace key only (disable Command+Delete)", key: .deleteWithBackspaceOnly)

        addDescription("Press Backspace to move files to trash. Command+Delete will be disabled.", wrapWidth: 450)

        addSpacer(20)

        // Confirmations & Progress section
        addTitle("Confirmations & Progress:")

        // Confirm copy operations
        addCheckbox(title: "Confirm copy/paste operations", key: .confirmCopyOperations)
        
        // Confirm move operations
        addCheckbox(title: "Confirm move operations", key: .confirmMoveOperations)
        
        // Confirm delete operations
        addCheckbox(title: "Confirm delete operations", key: .confirmDeleteOperations)

        addDescription("Show confirmation dialogs with item counts, sizes, and available space before executing operations.", wrapWidth: 450)

        addSpacer(15)

        // Show progress
        addCheckbox(title: "Show progress sheets during operations", key: .showOperationProgress)

        addDescription("Display a progress dialog for multi-file copy, move, paste, and delete operations.", wrapWidth: 450)
    }
}
