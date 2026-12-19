import Cocoa

/// Unified error presentation helper for batched and individual operation failures.
@MainActor
enum ErrorPresenter {
    /// Presents a batched failure summary in a standard modal or sheet.
    static func present(failures: [String], title: String, window: NSWindow?) {
        guard !failures.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = failures.prefix(8).joined(separator: "\n")
            + (failures.count > 8 ? "\n… and \(failures.count - 8) more." : "")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.text("OK"))
        if let targetWindow = window ?? NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: targetWindow)
        } else if !isRunningTests {
            alert.runModal()
        }
    }

    private static var isRunningTests: Bool {
        NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Presents a single error message in a standard modal or sheet.
    static func presentError(_ message: String, title: String = L10n.text("Error"), window: NSWindow?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.text("OK"))
        if let targetWindow = window ?? NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: targetWindow)
        } else if !isRunningTests {
            alert.runModal()
        }
    }
}
