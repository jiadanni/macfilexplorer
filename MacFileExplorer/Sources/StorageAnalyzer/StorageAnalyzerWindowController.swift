//
//  StorageAnalyzerWindowController.swift
//  MacFileExplorer
//
//  Main window controller for Storage Analyzer
//

import Cocoa

class StorageAnalyzerWindowController: NSWindowController {

    /// Keeps the window's controller alive while its window is in use.
    private static var current: StorageAnalyzerWindowController?

    /// Shows the analyzer window, reusing the one already open.
    static func show() {
        let controller = current ?? StorageAnalyzerWindowController()
        current = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Initialization

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "Storage Analyzer"
        window.minSize = NSSize(width: 700, height: 500)
        window.isReleasedWhenClosed = false

        self.init(window: window)
        window.contentViewController = StorageAnalyzerTabViewController()
        window.delegate = self
    }
}

// MARK: - NSWindowDelegate
extension StorageAnalyzerWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if Self.current === self { Self.current = nil }
    }
}
