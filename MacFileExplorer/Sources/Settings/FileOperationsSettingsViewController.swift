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
        addTitle("Progress & Confirmation:")

        addCheckbox(title: "Show details window when copying", key: .confirmCopyOperations)
        
        addCheckbox(title: "Show details window when moving", key: .confirmMoveOperations)
        
        addCheckbox(title: "Ask before moving to the Trash", key: .confirmDeleteOperations)

        addDescription("The details window shows sizes, speed and a Pause button. Copying starts at once; you can cancel it there.", wrapWidth: 450)

        addSpacer(15)

        // Show progress
        addCheckbox(title: "Show progress sheets during operations", key: .showOperationProgress)

        addDescription("When the details window is off, show a small progress sheet with a Cancel button instead.", wrapWidth: 450)
    }
}
