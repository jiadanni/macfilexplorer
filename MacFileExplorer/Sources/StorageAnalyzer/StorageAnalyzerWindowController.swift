//
//  StorageAnalyzerWindowController.swift
//  MacFileExplorer
//
//  Main window controller for Storage Analyzer
//

import Cocoa

class StorageAnalyzerWindowController: NSWindowController {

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

        self.init(window: window)
        window.contentViewController = StorageAnalyzerTabViewController()
    }
}
