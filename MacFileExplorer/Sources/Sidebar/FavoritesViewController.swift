import Cocoa

class FavoritesViewController: NSViewController {
    
    weak var delegate: SidebarDelegate?
    var favoriteItems: [SidebarItem] = []
    var tableView: NSTableView!
    private let settings: SettingsStoreProtocol

    init(settings: SettingsStoreProtocol = SettingsStore.shared) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
        settings.addDelegate(self)
    }

    required init?(coder: NSCoder) {
        self.settings = SettingsStore.shared
        super.init(coder: coder)
        settings.addDelegate(self)
    }
    
    deinit {
        settings.removeDelegate(self)
    }

    var contentHeight: CGFloat {
        let rowHeight = SidebarMetrics.rowHeight
        let rowCount = CGFloat(favoriteItems.count)
        return rowCount * rowHeight
    }

    override func loadView() {
        view = NSView()
        setupUI()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        loadFavorites()
    }
    
    private func setupUI() {
        tableView = NSTableView()
        tableView.headerView = nil
        tableView.rowSizeStyle = .small
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.action = #selector(tableViewClicked(_:))
        tableView.menu = createContextMenu()
        tableView.menu?.delegate = self // Set menu delegate
        
        tableView.registerForDraggedTypes([.string, .fileURL])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.setAccessibilityIdentifier("FavoritesTable")
        
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("FavoritesColumn"))
        column.width = 180
        tableView.addTableColumn(column)
        
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.documentView = tableView
        
        view.addSubview(scrollView)
        
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    private static let folderGlyph: NSImage = NSImage.mfeSymbol(named: "folder", accessibilityDescription: nil) ?? NSWorkspace.shared.icon(for: .folder)

    /// Shows the user's saved list exactly as saved, or the defaults if nothing was ever saved.
    ///
    /// `saveFavorites()` has always stored the complete visible list, so a saved list is used
    /// as is and a default the user removed stays removed.
    func loadFavorites() {
        let savedPaths = settings.sidebarFavorites
        let hasSavedList = !savedPaths.isEmpty || settings.value(forKey: UserDefaults.Keys.sidebarFavorites.rawValue) != nil
        favoriteItems = hasSavedList ? savedPaths.map(Self.item(forPath:)) : Self.defaultItems
        tableView.reloadData()
    }

    private static var defaultItems: [SidebarItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        func item(_ name: String, _ url: URL, symbol: String) -> SidebarItem {
            SidebarItem(name: name, url: url, icon: NSImage.mfeSymbol(named: symbol, accessibilityDescription: nil) ?? folderGlyph)
        }
        return [
            item("Desktop", home.appendingPathComponent("Desktop"), symbol: "desktopcomputer"),
            item("Documents", home.appendingPathComponent("Documents"), symbol: "doc"),
            item("Downloads", home.appendingPathComponent("Downloads"), symbol: "arrow.down.circle"),
            item("Applications", URL(fileURLWithPath: "/Applications"), symbol: "square.grid.2x2"),
            item("Home", home, symbol: "house")
        ]
    }

    /// Standard folders keep their name and symbol; anything else is shown as a plain item.
    private static func item(forPath path: String) -> SidebarItem {
        if let standard = defaultItems.first(where: { $0.url.path == path }) { return standard }
        let url = URL(fileURLWithPath: path)
        let isDirectory = url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        return SidebarItem(name: url.lastPathComponent, url: url, icon: isDirectory ? folderGlyph : NSWorkspace.shared.icon(forFile: path))
    }

    func saveFavorites() {
        let favoritePaths = favoriteItems.map { $0.url.path }
        // Update settings directly (already references the same object)
        settings.sidebarFavorites = favoritePaths
    }

    func addFavorite(item: FileItem) {
        let icon = item.isDirectory ? Self.folderGlyph : item.icon(useGrayscale: settings.useGrayscaleIcons)
        let sidebarItem = SidebarItem(name: item.name, url: item.url, icon: icon)
        if !favoriteItems.contains(where: { $0.url.path == sidebarItem.url.path }) {
            favoriteItems.append(sidebarItem)
            tableView.reloadData()
            saveFavorites()
        }
    }
    
    @objc private func tableViewClicked(_ sender: NSTableView) {
        let row = sender.clickedRow
        guard row >= 0, row < favoriteItems.count else { return }
        
        let item = favoriteItems[row]
        
        if let event = NSApp.currentEvent, event.modifierFlags.contains(.command) {
            // Ideally delegate this up to split view controller logic if possible
            // But since parent might be SidebarViewController, we might need a delegate method for opening in new tab
            // For now, let's keep it simple and assume standard selection or try to find parent split view
             if let splitVC = view.window?.contentViewController as? SplitViewController {
                 splitVC.openLocationInNewTab(item.url)
             } else {
                 delegate?.sidebarDidSelectLocation(item.url)
             }
        } else {
            delegate?.sidebarDidSelectLocation(item.url)
        }
    }
    
    private func createContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Open", action: #selector(contextMenuOpen(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Open in New Tab", action: #selector(contextMenuOpenInNewTab(_:)), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Show in Finder", action: #selector(contextMenuShowInFinder(_:)), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Remove from Favorites", action: #selector(contextMenuRemoveFromFavorites(_:)), keyEquivalent: "")
        return menu
    }
    
    @objc private func contextMenuOpen(_ sender: Any) {
         let row = tableView.clickedRow
         guard row >= 0, row < favoriteItems.count else { return }
         delegate?.sidebarDidSelectLocation(favoriteItems[row].url)
    }

    @objc private func contextMenuOpenInNewTab(_ sender: Any) {
         let row = tableView.clickedRow
         guard row >= 0, row < favoriteItems.count else { return }
         if let splitVC = view.window?.contentViewController as? SplitViewController {
             splitVC.openLocationInNewTab(favoriteItems[row].url)
         }
    }

    @objc private func contextMenuShowInFinder(_ sender: Any) {
         let row = tableView.clickedRow
         guard row >= 0, row < favoriteItems.count else { return }
         NSWorkspace.shared.activateFileViewerSelecting([favoriteItems[row].url])
    }

    @objc private func contextMenuRemoveFromFavorites(_ sender: Any) {
         let row = tableView.clickedRow
         guard row >= 0, row < favoriteItems.count else { return }
         favoriteItems.remove(at: row)
         tableView.reloadData()
         saveFavorites()
    }
}

extension FavoritesViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        return favoriteItems.count
    }
    
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = favoriteItems[row]
        let cellView = NSTableCellView()
        
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.image = item.icon
        
        let textField = NSTextField()
        textField.isBordered = false
        textField.backgroundColor = .clear
        textField.isEditable = false
        textField.font = AppDesignSystem.Typography.sidebarRow
        textField.lineBreakMode = .byTruncatingTail
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.stringValue = item.name
        
        cellView.addSubview(imageView)
        cellView.addSubview(textField)
        
        // Template glyphs (SF Symbols) take the accent tint, per the design
        if item.icon?.isTemplate == true {
            imageView.contentTintColor = .customAccentColor
        }

        NSLayoutConstraint.activate(SidebarMetrics.iconAndLabelConstraints(imageView: imageView, textField: textField, in: cellView))
        
        return cellView
    }
    
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        return SidebarMetrics.rowHeight
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SidebarMetrics.makeRowView()
    }
    
    // Drag & Drop
    func tableView(_ tableView: NSTableView, writeRowsWith rowIndexes: IndexSet, to pboard: NSPasteboard) -> Bool {
        let data = try? NSKeyedArchiver.archivedData(withRootObject: rowIndexes, requiringSecureCoding: false)
        pboard.declareTypes([.string], owner: self)
        pboard.setData(data, forType: .string)
        return true
    }
    
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        if info.draggingPasteboard.types?.contains(.fileURL) == true {
            guard dropOperation == .on, row >= 0, row < favoriteItems.count else { return [] }
            return FileDropTransfer.operation(for: FileDropTransfer.fileURLs(from: info),
                                              destination: favoriteItems[row].url,
                                              optionKeyHeld: NSEvent.modifierFlags.contains(.option), sourceMask: info.draggingSourceOperationMask)
        }
        if dropOperation == .above { return .move }
        return []
    }
    
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
         // Reordering
         if dropOperation == .above {
             guard let data = info.draggingPasteboard.data(forType: .string),
                   let rowIndexes = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: [NSIndexSet.self], from: data) as? IndexSet,
                   let draggedRow = rowIndexes.first,
                   favoriteItems.indices.contains(draggedRow) else { return false }
             
             let item = favoriteItems[draggedRow]
             favoriteItems.remove(at: draggedRow)
             var insertionRow = row
             if draggedRow < insertionRow { insertionRow -= 1 }
             favoriteItems.insert(item, at: insertionRow)
             tableView.reloadData()
             saveFavorites()
             return true
         }
         
         // File drop
         if dropOperation == .on, row >= 0, row < favoriteItems.count {
              let urls = FileDropTransfer.fileURLs(from: info)
              let destination = favoriteItems[row].url
              let operation = FileDropTransfer.operation(for: urls, destination: destination, optionKeyHeld: NSEvent.modifierFlags.contains(.option), sourceMask: info.draggingSourceOperationMask)
              guard operation != [] else { return false }
              return FileDropTransfer.perform(operation, urls: urls, into: destination, window: view.window)
         }
         
         return false
    }
}

extension FavoritesViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        // Enforce validations if needed
         let row = tableView.clickedRow
         let hasSelection = row >= 0 && row < favoriteItems.count
         
         menu.item(withTitle: "Open")?.isEnabled = hasSelection
         menu.item(withTitle: "Open in New Tab")?.isEnabled = hasSelection
         menu.item(withTitle: "Show in Finder")?.isEnabled = hasSelection
         menu.item(withTitle: "Remove from Favorites")?.isEnabled = hasSelection
    }
}

// MARK: - SettingsStoreDelegate
extension FavoritesViewController: SettingsStoreDelegate {
    func settingsStoreDidUpdateIconAppearance(_ settingsStore: SettingsStoreProtocol) {
        tableView.reloadData()
    }

    func settingsStoreDidUpdateAccentColor(_ settingsStore: SettingsStoreProtocol) {
        tableView.reloadData()
    }
    
    func settingsStore(_ settingsStore: SettingsStoreProtocol, hiddenFilesStateDidChange isVisible: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, previewPaneVisibilityDidChange isVisible: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, showFileExtensionsDidChange show: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, easySelectDidChange enabled: Bool) {}
}
