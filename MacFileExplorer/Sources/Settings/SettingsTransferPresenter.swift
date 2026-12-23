import Cocoa

/// Export, import and reset of all settings, with their panels and alerts.
///
/// Import and reset replace stored values wholesale, so both drop staged edits (which would
/// otherwise overwrite the new values on the next Apply) and then call `onStoreReplaced`.
/// `SettingsStore` itself tells the rest of the app what changed.
final class SettingsTransferPresenter {
    var onStoreReplaced: () -> Void = {}

    private let pending: PendingSettings
    private var settingsStore: SettingsStoreProtocol { pending.settingsStore }

    init(pending: PendingSettings) {
        self.pending = pending
    }

    // MARK: Operations

    func exportSettings(to url: URL) throws {
        try SettingsPortability.exportData(from: settingsStore).write(to: url, options: .atomic)
    }

    /// An unreadable file throws before anything, including staged edits, is touched.
    func importSettings(from url: URL) throws -> (applied: [String], ignored: [String]) {
        let result = try SettingsPortability.importData(Data(contentsOf: url), into: settingsStore)
        storeWasReplaced()
        return result
    }

    func resetToDefaults() {
        settingsStore.resetToDefaults()
        storeWasReplaced()
    }

    private func storeWasReplaced() {
        pending.cancelChanges()
        onStoreReplaced()
    }

    // MARK: Panels and alerts

    func presentExport() {
        let savePanel = NSSavePanel()
        savePanel.title = "Export Settings"
        savePanel.message = "Choose a location to save your settings"
        savePanel.nameFieldStringValue = AppConfig.settingsExportFileName
        savePanel.allowedContentTypes = [.json]
        savePanel.canCreateDirectories = true

        savePanel.begin { response in
            guard response == .OK, let url = savePanel.url else { return }
            do {
                try self.exportSettings(to: url)
                self.showAlert("Export Successful", "Your settings have been exported successfully.")
            } catch {
                self.showAlert("Export Failed", "Failed to export settings: \(error.localizedDescription)", style: .critical)
            }
        }
    }

    func presentImport() {
        let openPanel = NSOpenPanel()
        openPanel.title = "Import Settings"
        openPanel.message = "Select a settings file to import"
        openPanel.allowedContentTypes = [.json]
        openPanel.allowsMultipleSelection = false

        openPanel.begin { response in
            guard response == .OK, let url = openPanel.url else { return }
            do {
                let result = try self.importSettings(from: url)
                var message = "Imported \(result.applied.count) setting(s). Some changes may require restarting the application to take effect."
                if !result.ignored.isEmpty {
                    message += "\n\nIgnored \(result.ignored.count) unrecognised or incompatible entr\(result.ignored.count == 1 ? "y" : "ies")."
                }
                self.showAlert("Import Successful", message)
            } catch {
                self.showAlert("Import Failed", "Failed to import settings: \(error.localizedDescription)", style: .critical)
            }
        }
    }

    func presentReset() {
        let alert = NSAlert()
        alert.messageText = "Reset to Defaults"
        alert.informativeText = "Are you sure you want to reset all settings to their default values? This action cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        resetToDefaults()
        showAlert("Settings Reset", "All settings have been reset to their default values. Some changes may require restarting the application to take effect.")
    }

    private func showAlert(_ title: String, _ message: String, style: NSAlert.Style = .informational) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
