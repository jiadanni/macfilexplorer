//
//  StorageAnalyzerTabViewController.swift
//  MacFileExplorer
//
//  Wrapper for Storage Analyzer to display in a tab
//

import Cocoa
import Quartz

class StorageAnalyzerTabViewController: NSViewController, SplitPaneViewControllerDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {

    weak var delegate: SplitPaneViewControllerDelegate?

    private var splitViewController: NSSplitViewController!
    private var listViewController: StorageListViewController!
    private var summaryViewController: StorageSummaryViewController!
    private var toolbarContainer: NSView!
    private var contentContainer: NSView!

    private var backButton: NSButton!
    private var searchField: NSSearchField!
    private var rescanButton: NSButton!
    private var newScanButton: NSButton!

    private var engine: StorageAnalyzerEngine!
    private var rootURL: URL?
    private var scanOptions = StorageAnalyzerEngine.ScanOptions.default
    private var rootItem: StorageItem?
    private var quickLookURLs: [URL] = []

    private var progressViewController: StorageProgressViewController?
    private var progressSheet: NSWindow?
    private var scopeSheet: NSWindow?

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // Show scope selection dialog on first appearance if no scan has been performed
        if rootURL == nil {
            // Defer to ensure window is fully set up
            Task { @MainActor [weak self] in
                self?.showScopeSelectionDialog()
            }
        }
    }

    deinit {
        // Closing the tab must not leave a scan or its floating panels behind.
        engine?.cancel()
        let panels = [progressSheet, scopeSheet].compactMap { $0 }
        guard !panels.isEmpty else { return }
        Task { @MainActor in panels.forEach { $0.close() } }
    }

    private func setupUI() {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        // Create engine
        engine = StorageAnalyzerEngine()

        // Toolbar container
        toolbarContainer = NSView()
        toolbarContainer.translatesAutoresizingMaskIntoConstraints = false
        toolbarContainer.wantsLayer = true
        toolbarContainer.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        view.addSubview(toolbarContainer)

        setupToolbar()

        // Content container
        contentContainer = NSView()
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentContainer)

        // Create view controllers
        listViewController = StorageListViewController()
        listViewController.delegate = self

        summaryViewController = StorageSummaryViewController()

        // Create split view
        splitViewController = NSSplitViewController()
        splitViewController.splitView.isVertical = true
        splitViewController.splitView.dividerStyle = .thin

        let listItem = NSSplitViewItem(viewController: listViewController)
        listItem.canCollapse = false
        listItem.minimumThickness = 400

        let summaryItem = NSSplitViewItem(sidebarWithViewController: summaryViewController)
        summaryItem.canCollapse = false
        summaryItem.minimumThickness = 250
        summaryItem.maximumThickness = 350

        splitViewController.addSplitViewItem(listItem)
        splitViewController.addSplitViewItem(summaryItem)

        addChild(splitViewController)
        contentContainer.addSubview(splitViewController.view)
        splitViewController.view.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            toolbarContainer.topAnchor.constraint(equalTo: view.topAnchor),
            toolbarContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbarContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbarContainer.heightAnchor.constraint(equalToConstant: 40),

            contentContainer.topAnchor.constraint(equalTo: toolbarContainer.bottomAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            splitViewController.view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            splitViewController.view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            splitViewController.view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            splitViewController.view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor)
        ])
    }

    private func setupToolbar() {
        // Back button (leaves a folder opened by double-click)
        backButton = NSButton()
        backButton.image = NSImage.mfeSymbol(named: "chevron.left", accessibilityDescription: "Back")
        backButton.bezelStyle = .texturedRounded
        backButton.target = self
        backButton.action = #selector(backAction(_:))
        backButton.toolTip = "Back to the enclosing folder"
        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.isEnabled = false
        toolbarContainer.addSubview(backButton)

        // New Scan button
        newScanButton = NSButton()
        newScanButton.title = "New Scan"
        newScanButton.bezelStyle = .rounded
        newScanButton.target = self
        newScanButton.action = #selector(newScanAction(_:))
        newScanButton.translatesAutoresizingMaskIntoConstraints = false
        toolbarContainer.addSubview(newScanButton)

        // Rescan button
        rescanButton = NSButton()
        rescanButton.image = NSImage.mfeSymbol(named: "arrow.clockwise", accessibilityDescription: "Rescan")
        rescanButton.bezelStyle = .texturedRounded
        rescanButton.target = self
        rescanButton.action = #selector(rescanAction(_:))
        rescanButton.toolTip = "Rescan current location"
        rescanButton.translatesAutoresizingMaskIntoConstraints = false
        rescanButton.isEnabled = false
        toolbarContainer.addSubview(rescanButton)

        // Search field
        searchField = NSSearchField()
        searchField.placeholderString = "Search..."
        searchField.target = self
        searchField.action = #selector(searchFieldChanged(_:))
        searchField.translatesAutoresizingMaskIntoConstraints = false
        toolbarContainer.addSubview(searchField)

        NSLayoutConstraint.activate([
            backButton.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor, constant: 12),
            backButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 30),
            backButton.heightAnchor.constraint(equalToConstant: 26),

            newScanButton.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 8),
            newScanButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),

            rescanButton.leadingAnchor.constraint(equalTo: newScanButton.trailingAnchor, constant: 8),
            rescanButton.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            rescanButton.widthAnchor.constraint(equalToConstant: 30),
            rescanButton.heightAnchor.constraint(equalToConstant: 26),

            searchField.trailingAnchor.constraint(equalTo: toolbarContainer.trailingAnchor, constant: -12),
            searchField.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            searchField.widthAnchor.constraint(equalToConstant: 200)
        ])
    }

    // MARK: - Scope Selection

    private func showScopeSelectionDialog() {
        if let scopeSheet {
            scopeSheet.makeKeyAndOrderFront(nil)
            return
        }
        guard let window = view.window else {
            debugLog("Warning: Cannot show scope selection - view has no window")
            return
        }
        
        let scopeVC = StorageScopeSelectionViewController()
        scopeVC.completionHandler = { [weak self] url, options in
            // Deferred so the panel is not torn down inside its own button action.
            Task { @MainActor in
                self?.closeScopePanel()
                self?.startScan(url: url, options: options)
            }
        }

        scopeVC.cancelHandler = { [weak self] in
            self?.closeScopePanel()
            self?.closeIfNothingScanned()
        }

        // Create a floating panel instead of modal sheet
        let sheet = NSPanel(contentViewController: scopeVC)
        sheet.styleMask = [.titled, .closable, .resizable]
        sheet.title = "Select Scan Scope"
        sheet.isReleasedWhenClosed = false
        sheet.level = .floating
        sheet.hidesOnDeactivate = false
        sheet.delegate = self
        scopeSheet = sheet

        // Position relative to parent window
        let parentFrame = window.frame
        let sheetSize = NSSize(width: 500, height: 600)
        sheet.setContentSize(sheetSize)
        let x = parentFrame.midX - sheetSize.width / 2
        let y = parentFrame.midY - sheetSize.height / 2
        sheet.setFrameOrigin(NSPoint(x: x, y: y))

        sheet.makeKeyAndOrderFront(nil)
    }

    /// Clears the reference before closing, so `windowWillClose` can tell this from the user
    /// dismissing the panel.
    private func closeScopePanel() {
        let sheet = scopeSheet
        scopeSheet = nil
        sheet?.close()
    }

    /// Closes the tab (or stand-alone window) when the user backs out before the first scan.
    private func closeIfNothingScanned() {
        // Only the selected tab's view is in a window; never close a different tab.
        guard rootURL == nil, let window = view.window else { return }
        if let tabController = delegate as? TabBarController {
            tabController.closeCurrentTab()
        } else if window.contentViewController === self {
            window.close()
        }
    }

    // MARK: - Scanning

    private func startScan(url: URL, options: StorageAnalyzerEngine.ScanOptions, bypassCache: Bool = false) {
        // Check Full Disk Access permission if scanning root
        if url.path == "/" {
            let status = PermissionsManager.shared.checkPermissionStatus(for: .fullDiskAccess)
            if status != .granted {
                showFullDiskAccessAlert()
                return
            }
        }

        rootURL = url
        scanOptions = options

        // Show progress sheet
        hideProgressSheet()
        showProgressSheet()

        // Enable rescan button
        rescanButton.isEnabled = true

        // Start scan
        engine.startScan(url: url, options: options, delegate: self, bypassCache: bypassCache)
    }

    private func showProgressSheet() {
        let progressVC = StorageProgressViewController()
        progressVC.cancelHandler = { [weak self] in
            self?.engine.cancel()
        }
        progressVC.closeHandler = { [weak self] in
            self?.hideProgressSheet()
        }

        self.progressViewController = progressVC

        // Create a floating panel instead of modal sheet
        let sheet = NSPanel(contentViewController: progressVC)
        sheet.styleMask = [.titled, .closable, .utilityWindow, .nonactivatingPanel]
        sheet.title = "Scanning..."
        sheet.level = .floating
        sheet.isFloatingPanel = true
        sheet.hidesOnDeactivate = false
        sheet.isReleasedWhenClosed = false
        sheet.delegate = self

        progressSheet = sheet

        // Show as floating window instead of modal sheet
        if let parentWindow = view.window {
            // Position relative to parent window
            let parentFrame = parentWindow.frame
            let sheetSize = sheet.frame.size
            let x = parentFrame.midX - sheetSize.width / 2
            let y = parentFrame.midY - sheetSize.height / 2
            sheet.setFrameOrigin(NSPoint(x: x, y: y))
        }

        sheet.makeKeyAndOrderFront(nil)
    }

    private func hideProgressSheet() {
        // Cleared first: closing a panel that is still referenced means the user closed it.
        let sheet = progressSheet
        progressSheet = nil
        progressViewController = nil
        sheet?.close()
    }

    private func showFullDiskAccessAlert() {
        let alert = NSAlert()
        alert.messageText = "Full Disk Access Required"
        alert.informativeText = "To scan the entire system, \(AppConfig.appName) needs Full Disk Access. Would you like to grant this permission in System Preferences?"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open System Preferences")
        alert.addButton(withTitle: "Choose Different Folder")
        alert.addButton(withTitle: "Cancel")

        if let window = view.window {
            alert.beginSheetModal(for: window) { response in
                if response == .alertFirstButtonReturn {
                    PermissionsManager.shared.openSystemPreferences(for: .fullDiskAccess)
                } else if response == .alertSecondButtonReturn {
                    self.showScopeSelectionDialog()
                }
            }
        }
    }

    // MARK: - Actions

    @objc private func searchFieldChanged(_ sender: NSSearchField) {
        listViewController.setSearchText(sender.stringValue)
    }

    @objc private func rescanAction(_ sender: Any) {
        rescan()
    }

    /// Scans the same folder again with the same options, ignoring any cached result.
    private func rescan() {
        guard let url = rootURL else { return }
        startScan(url: url, options: scanOptions, bypassCache: true)
    }

    @objc private func backAction(_ sender: Any) {
        listViewController.drillUp()
    }

    @objc private func newScanAction(_ sender: Any) {
        showScopeSelectionDialog()
    }

    // MARK: - SplitPaneViewControllerDelegate (stub methods for protocol conformance)

    func splitPane(_ splitPane: SplitPaneViewController, directoryDidChangeTo path: String) {
        // Not applicable for Storage Analyzer
    }

    func splitPaneOpenInNewTab(url: URL) {
        delegate?.splitPaneOpenInNewTab(url: url)
    }

    func splitPane(_ splitPane: SplitPaneViewController, didUpdateSelection selectedCount: Int, totalSize: Int64) {
        // Not applicable
    }

    func splitPane(_ splitPane: SplitPaneViewController, didUpdateDiskSpace diskSpace: String?) {
        // Not applicable
    }

    func splitPaneDidRequestAddToFavorites(item: FileItem) {
        // Not applicable
    }
    
    func splitPaneDidRequestOpenTerminal(at path: String) {
        // Not applicable
    }
}

// MARK: - StorageAnalyzerDelegate
extension StorageAnalyzerTabViewController: StorageAnalyzerDelegate {
    func analyzerDidStart(totalItems: Int) {
        // Progress sheet already shown
    }

    func analyzerDidProgress(currentPath: String, itemsScanned: Int, totalSize: Int64) {
        progressViewController?.updateProgress(
            currentPath: currentPath,
            itemsScanned: itemsScanned,
            totalSize: totalSize
        )
    }

    func analyzerDidComplete(rootItem: StorageItem, duration: TimeInterval) {
        Task { @MainActor [weak self] in
            self?.rootItem = rootItem
            self?.listViewController.setRootItem(rootItem)
            self?.summaryViewController.setRootItem(rootItem)

            // Hide progress sheet
            self?.hideProgressSheet()

            // Show completion message
            let alert = NSAlert()
            alert.messageText = "Scan Complete"
            alert.informativeText = "Scanned \(rootItem.fileCount) files in \(String(format: "%.1f", duration)) seconds.\nTotal size: \(rootItem.formattedSize)"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            if let window = self?.view.window {
                alert.beginSheetModal(for: window)
            }
        }
    }

    func analyzerDidFail(error: String) {
        progressViewController?.setScanFailed(error: error)
        let failedSheet = progressSheet
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            // A new scan may have replaced the panel in the meantime.
            guard let self, self.progressSheet === failedSheet else { return }
            self.hideProgressSheet()
        }
    }

    func analyzerWasCancelled() {
        hideProgressSheet()
    }
}

// MARK: - StorageListViewDelegate
extension StorageAnalyzerTabViewController: StorageListViewDelegate {
    func listViewDidSelectItem(_ item: StorageItem) {
        summaryViewController.setSelectedItem(item)
    }

    func listViewDidDoubleClickItem(_ item: StorageItem) {
        // Already handled by list view (drill down)
    }

    func listViewDidChangeLocation(canGoBack: Bool) {
        backButton.isEnabled = canGoBack
    }

    func listViewDidRequestAction(_ action: StorageAction, items: [StorageItem]) {
        switch action {
        case .open:
            for item in items {
                NSWorkspace.shared.open(item.url)
            }

        case .quickLook:
            showQuickLook(for: items.map { $0.url })

        case .showInMainViewer:
            // Open in a new file browser tab
            if let first = items.first {
                delegate?.splitPaneOpenInNewTab(url: first.url)
            }

        case .moveToTrash:
            moveItemsToTrash(items)

        case .revealInFinder:
            for item in items {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }

        case .copyPath:
            let paths = items.map { $0.url.path }.joined(separator: "\n")
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(paths, forType: .string)
        }
    }

    private func moveItemsToTrash(_ items: [StorageItem]) {
        let alert = NSAlert()
        alert.messageText = "Move to Trash"
        alert.informativeText = StorageTrash.confirmationText(for: items.map { $0.name })
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")

        guard let window = view.window else { return }
        let urls = items.map { $0.url }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            Task { @MainActor in
                let failures = await StorageTrash.moveToTrash(urls)
                StorageTrash.presentFailures(failures, in: window)

                // Totals of this folder and of any scanned parent are out of date now.
                if let self, failures.count < urls.count, let url = self.rootURL {
                    StorageAnalyzerEngine.invalidateCache(for: url)
                    self.rescan()
                }
            }
        }
    }
}

// MARK: - NSWindowDelegate
extension StorageAnalyzerTabViewController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }

        // If this is the scope panel being closed
        if window == scopeSheet {
            scopeSheet = nil
            closeIfNothingScanned()
        } else if window == progressSheet {
            // Closing the panel by its close box means "stop".
            progressSheet = nil
            progressViewController = nil
            engine.cancel()
        }
    }

    // MARK: - Quick Look

    func showQuickLook(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        quickLookURLs = urls
        if let panel = QLPreviewPanel.shared() {
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        return quickLookURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard index < quickLookURLs.count else { return nil }
        return quickLookURLs[index] as QLPreviewItem
    }
}

/// Shared "move to Trash" step for the storage analyzer, which previously swallowed failures.
enum StorageTrash {
    /// Moves each item to the Trash off the main thread and returns a description of every failure.
    static func moveToTrash(_ urls: [URL]) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            FileOperationService.moveToTrash(items: urls).failures
        }.value
    }

    /// Names what is about to be trashed, so a mistaken target is visible before confirming.
    static func confirmationText(for names: [String]) -> String {
        if names.count == 1 {
            return "Are you sure you want to move “\(names[0])” to the Trash?"
        }
        let limit = 8
        var lines = names.prefix(limit).map { "• \($0)" }
        if names.count > limit { lines.append("… and \(names.count - limit) more") }
        return "Are you sure you want to move these \(names.count) items to the Trash?\n\n" + lines.joined(separator: "\n")
    }

    @MainActor
    static func presentFailures(_ failures: [String], in window: NSWindow?) {
        ErrorPresenter.present(failures: failures, title: L10n.text("Some items could not be moved to the Trash"), window: window)
    }
}
