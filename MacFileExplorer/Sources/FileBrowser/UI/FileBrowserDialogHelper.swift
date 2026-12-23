import Cocoa

/// Helper for common dialog operations and user interactions.
/// Extracted to reduce FileBrowserViewController complexity.

class FileBrowserDialogHelper {
    
    /// Presents a text input dialog.
    static func showTextInputDialog(title: String, message: String, defaultValue: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        textField.stringValue = defaultValue
        alert.accessoryView = textField
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            return textField.stringValue
        }
        return nil
    }
    
    /// Presents an error dialog.
    static func showError(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    /// Presents a rename dialog with validation.
    static func showRenameDialog(currentName: String) -> String? {
        guard let newName = showTextInputDialog(
            title: "Rename Item",
            message: "Enter the new name:",
            defaultValue: currentName
        ) else {
            return nil
        }
        
        // Validate new name
        if newName.isEmpty {
            showError(title: "Invalid Name", message: "The file name cannot be empty.")
            return showRenameDialog(currentName: currentName)
        }
        
        if newName.contains("/") {
            showError(title: "Invalid Name", message: "The file name cannot contain forward slashes.")
            return showRenameDialog(currentName: currentName)
        }
        
        if newName == "." || newName == ".." {
            showError(title: "Invalid Name", message: "The name '\(newName)' is reserved.")
            return showRenameDialog(currentName: currentName)
        }
        
        return newName
    }
    
    /// Presents a new folder name dialog with validation.
    static func showNewFolderDialog() -> String? {
        guard let folderName = showTextInputDialog(
            title: "New Folder",
            message: "Enter the folder name:",
            defaultValue: "New Folder"
        ) else {
            return nil
        }
        
        // Validate folder name
        if folderName.isEmpty {
            showError(title: "Invalid Name", message: "The folder name cannot be empty.")
            return showNewFolderDialog()
        }
        
        if folderName.contains("/") {
            showError(title: "Invalid Name", message: "The folder name cannot contain forward slashes.")
            return showNewFolderDialog()
        }
        
        return folderName
    }
    
    /// Presents a new file name dialog with validation.
    static func showNewFileDialog() -> String? {
        guard let fileName = showTextInputDialog(
            title: "New File",
            message: "Enter the file name:",
            defaultValue: "untitled"
        ) else {
            return nil
        }
        
        // Validate file name
        if fileName.isEmpty {
            showError(title: "Invalid Name", message: "The file name cannot be empty.")
            return showNewFileDialog()
        }
        
        if fileName.contains("/") {
            showError(title: "Invalid Name", message: "The file name cannot contain forward slashes.")
            return showNewFileDialog()
        }
        
        return fileName
    }
}
