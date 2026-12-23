import Cocoa

class FolderOutlineViewController: NSViewController {
    
    weak var delegate: SidebarDelegate?
    var outlineView: NSOutlineView!
    var rootItem: FileItem!
    private let settings: SettingsStoreProtocol
    private let rootURL: URL
    private var rootLoadTask: Task<Void, Never>?
    private var revealTask: Task<Void, Never>?
    /// True while code, not the user, changes the outline: the selection must not navigate then.
    private var isUpdatingProgrammatically = false

    init(settings: SettingsStoreProtocol = SettingsStore.shared, rootURL: URL = URL(fileURLWithPath: "/")) {
        self.settings = settings
        self.rootURL = rootURL
        super.init(nibName: nil, bundle: nil)
        settings.addDelegate(self)
    }

    required init?(coder: NSCoder) {
        self.settings = SettingsStore.shared
        self.rootURL = URL(fileURLWithPath: "/")
        super.init(coder: coder)
        settings.addDelegate(self)
    }
    
    deinit {
        revealTask?.cancel()
        settings.removeDelegate(self)
    }

    override func loadView() {
        view = NSView()
        setupUI()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        rootItem = FileItem(url: rootURL)
        rootLoadTask = Task { @MainActor [weak self, rootItem] in
            await rootItem?.loadChildrenAsync(showsHiddenFiles: false)
            self?.withoutNavigating { self?.outlineView.reloadData() }
        }
    }
    
    private func setupUI() {
        let insetOutline = InsetOutlineView()
        insetOutline.leadingContentInset = SidebarMetrics.rowInset
        outlineView = insetOutline
        outlineView.headerView = nil
        outlineView.rowSizeStyle = .small
        outlineView.style = .plain
        outlineView.backgroundColor = .clear
        outlineView.rowHeight = SidebarMetrics.folderRowHeight
        outlineView.indentationPerLevel = 14
        outlineView.intercellSpacing = NSSize(width: 0, height: 0)
        outlineView.delegate = self
        outlineView.dataSource = self
        outlineView.target = self
        outlineView.setAccessibilityIdentifier("FolderOutline")
        outlineView.doubleAction = #selector(outlineViewDoubleClicked(_:))
        outlineView.action = #selector(outlineViewAction(_:))
        outlineView.menu = createContextMenu()
        outlineView.menu?.delegate = self
        
        outlineView.registerForDraggedTypes([.fileURL])
        
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("FolderColumn"))
        column.width = 180
        outlineView.addTableColumn(column)
        outlineView.outlineTableColumn = column
        
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.documentView = outlineView
        
        view.addSubview(scrollView)
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    // MARK: - Showing the current directory

    /// Expands the folder outline to show the specified directory.
    /// - Parameters:
    ///   - url: The directory URL to expand to
    ///   - force: If true, bypasses the expandSidebarToCurrentDirectory setting check
    func expandToCurrentDirectory(url: URL, force: Bool = false) {
        guard force || settings.expandSidebarToCurrentDirectory else { return }
        _ = view // loads the outline and the root item
        // Only the latest directory matters.
        revealTask?.cancel()
        revealTask = Task { @MainActor [weak self] in await self?.reveal(url) }
    }

    /// Walks down from the root, loading each folder in the background, and selects `url`.
    /// If the folder is not in the tree (e.g. it is hidden) its closest visible parent is
    /// scrolled into view and nothing is selected, so clicking that parent still opens it.
    private func reveal(_ url: URL) async {
        await rootLoadTask?.value
        guard !Task.isCancelled else { return }
        var item: FileItem = rootItem
        while !Self.isSame(item.url, url) {
            if item.needsChildLoading {
                await item.loadChildrenAsync(showsHiddenFiles: false)
                guard !Task.isCancelled else { return }
                withoutNavigating {
                    if item === rootItem {
                        outlineView.reloadData()
                    } else {
                        outlineView.reloadItem(item, reloadChildren: true)
                    }
                }
            }
            if item !== rootItem {
                withoutNavigating { outlineView.expandItem(item) }
            }
            guard let next = Self.child(of: item, towards: url) else { break }
            item = next
        }

        let row = outlineView.row(forItem: item)
        withoutNavigating {
            if row >= 0, Self.isSame(item.url, url) {
                outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            } else {
                outlineView.deselectAll(nil)
            }
        }
        if row >= 0 { outlineView.scrollRowToVisible(row) }
    }

    /// Runs a programmatic outline change whose selection notifications must not navigate.
    private func withoutNavigating(_ change: () -> Void) {
        let wasUpdating = isUpdatingProgrammatically
        isUpdatingProgrammatically = true
        change()
        isUpdatingProgrammatically = wasUpdating
    }

    /// The child that is, or contains, `url`. The root lists the home folder next to /Users,
    /// so the deepest match wins.
    private static func child(of item: FileItem, towards url: URL) -> FileItem? {
        // Children of a symlinked folder have resolved paths.
        let targets = [url.standardizedFileURL.path, url.resolvingSymlinksInPath().path]
        return (item.children ?? [])
            .filter { child in
                let path = child.url.standardizedFileURL.path
                return targets.contains { $0 == path || $0.hasPrefix(path + "/") }
            }
            .max { $0.url.path.count < $1.url.path.count }
    }

    private static func isSame(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.standardizedFileURL.path == rhs.standardizedFileURL.path
            || lhs.resolvingSymlinksInPath().path == rhs.resolvingSymlinksInPath().path
    }
    
    @objc private func outlineViewAction(_ sender: NSOutlineView) {
        if let event = NSApp.currentEvent, event.modifierFlags.contains(.command) {
            let row = sender.clickedRow
            guard row >= 0 else { return }
            if let item = sender.item(atRow: row) as? FileItem {
                if let splitVC = view.window?.contentViewController as? SplitViewController {
                    splitVC.openLocationInNewTab(item.url)
                }
            }
        }
    }
    
    @objc private func outlineViewDoubleClicked(_ sender: NSOutlineView) {
        let row = sender.clickedRow
        guard row >= 0 else { return }
        if let fileItem = sender.item(atRow: row) as? FileItem {
            delegate?.sidebarDidSelectLocation(fileItem.url)
        }
    }
    
    private func createContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open", action: #selector(contextMenuOpen(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Open in New Tab", action: #selector(contextMenuOpenInNewTab(_:)), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Show in Finder", action: #selector(contextMenuShowInFinder(_:)), keyEquivalent: "")
        return menu
    }
    
    @objc private func contextMenuOpen(_ sender: Any) {
         let row = outlineView.clickedRow
         guard row >= 0, let item = outlineView.item(atRow: row) as? FileItem else { return }
         delegate?.sidebarDidSelectLocation(item.url)
    }

    @objc private func contextMenuOpenInNewTab(_ sender: Any) {
         let row = outlineView.clickedRow
         guard row >= 0, let item = outlineView.item(atRow: row) as? FileItem else { return }
         if let splitVC = view.window?.contentViewController as? SplitViewController {
             splitVC.openLocationInNewTab(item.url)
         }
    }

    @objc private func contextMenuShowInFinder(_ sender: Any) {
         let row = outlineView.clickedRow
         guard row >= 0, let item = outlineView.item(atRow: row) as? FileItem else { return }
         NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }
}

extension FolderOutlineViewController: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil { return rootItem?.children?.count ?? 0 }
        guard let fileItem = item as? FileItem else { return 0 }
        return fileItem.children?.count ?? 0
    }
    
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil { return rootItem?.children?[index] as Any }
        guard let fileItem = item as? FileItem,
              let children = fileItem.children,
              index < children.count else { return item as Any }
        return children[index]
    }
    
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let fileItem = item as? FileItem else { return false }
        return fileItem.isDirectory
    }
    
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let fileItem = item as? FileItem else { return nil }
        let cellView = NSTableCellView()
        
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.image = fileItem.icon(useGrayscale: settings.useGrayscaleIcons)
        
        let textField = NSTextField()
        textField.isBordered = false
        textField.backgroundColor = .clear
        textField.isEditable = false
        textField.font = AppDesignSystem.Typography.sidebarRow
        textField.lineBreakMode = .byTruncatingTail
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.stringValue = fileItem.displayName(showExtensions: settings.showFileExtensions)
        
        cellView.addSubview(imageView)
        cellView.addSubview(textField)
        
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: cellView.leadingAnchor, constant: 4),
            imageView.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16),
            
            textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
            textField.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
            textField.trailingAnchor.constraint(equalTo: cellView.trailingAnchor, constant: -4)
        ])
        
        return cellView
    }
    
    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        return SidebarMetrics.makeRowView()
    }
    
    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdatingProgrammatically, let outlineView = notification.object as? NSOutlineView else { return }
        let selectedRow = outlineView.selectedRow
        guard selectedRow >= 0 else { return }
        if let fileItem = outlineView.item(atRow: selectedRow) as? FileItem {
            delegate?.sidebarDidSelectLocation(fileItem.url)
        }
    }
    
    func outlineViewItemWillExpand(_ notification: Notification) {
        guard let expandedItem = notification.userInfo?["NSObject"] as? FileItem else { return }
        if expandedItem.needsChildLoading {
            Task { [weak self] in
                await expandedItem.loadChildrenAsync(showsHiddenFiles: false)
                await MainActor.run {
                    self?.withoutNavigating { self?.outlineView.reloadItem(expandedItem, reloadChildren: true) }
                }
            }
        }
    }
    
    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        guard let targetItem = item as? FileItem, targetItem.isDirectory else { return [] }
        return FileDropTransfer.operation(for: FileDropTransfer.fileURLs(from: info),
                                          destination: targetItem.url,
                                          optionKeyHeld: NSEvent.modifierFlags.contains(.option), sourceMask: info.draggingSourceOperationMask)
    }
    
    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let targetItem = item as? FileItem, targetItem.isDirectory else { return false }
        let urls = FileDropTransfer.fileURLs(from: info)
        let operation = FileDropTransfer.operation(for: urls, destination: targetItem.url, optionKeyHeld: NSEvent.modifierFlags.contains(.option), sourceMask: info.draggingSourceOperationMask)
        guard operation != [] else { return false }

        let succeeded = FileDropTransfer.perform(operation, urls: urls, into: targetItem.url, window: outlineView.window)
        // Refresh even after a partial failure: earlier items may already have been transferred.
        Task { [weak self] in
            await targetItem.loadChildrenAsync(showsHiddenFiles: false)
            await MainActor.run {
                self?.withoutNavigating { self?.outlineView.reloadItem(targetItem, reloadChildren: true) }
            }
        }
        return succeeded
    }
}

extension FolderOutlineViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
         let row = outlineView.clickedRow
         let hasSelection = row >= 0
         
         menu.item(withTitle: "Open")?.isEnabled = hasSelection
         menu.item(withTitle: "Open in New Tab")?.isEnabled = hasSelection
         menu.item(withTitle: "Show in Finder")?.isEnabled = hasSelection
    }
}

// MARK: - SettingsStoreDelegate
extension FolderOutlineViewController: SettingsStoreDelegate {
    func settingsStoreDidUpdateIconAppearance(_ settingsStore: SettingsStoreProtocol) {
        withoutNavigating { outlineView.reloadData() }
    }

    func settingsStoreDidUpdateAccentColor(_ settingsStore: SettingsStoreProtocol) {
        withoutNavigating { outlineView.reloadData() }
    }
    
    func settingsStore(_ settingsStore: SettingsStoreProtocol, hiddenFilesStateDidChange isVisible: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, previewPaneVisibilityDidChange isVisible: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, showFileExtensionsDidChange show: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, easySelectDidChange enabled: Bool) {}
}
