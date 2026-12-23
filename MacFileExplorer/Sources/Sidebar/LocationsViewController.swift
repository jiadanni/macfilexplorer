import Cocoa

class LocationsViewController: NSViewController {
    
    weak var delegate: SidebarDelegate?
    var driveItems: [SidebarItem] = []
    var tableView: NSTableView!
    /// Called once, when the volumes have been read for the first time.
    var onInitialLoad: (() -> Void)?

    private let settings: SettingsStoreProtocol
    private let loadVolumes: @Sendable () -> [MountedVolume]
    private var loadTask: Task<Void, Never>?
    private var hasLoaded = false
    /// Row the open context menu belongs to. Kept by value because the list can reload meanwhile.
    private var menuItem: SidebarItem?

    /// - Parameter loadVolumes: called off the main thread; replaced in tests.
    init(settings: SettingsStoreProtocol = SettingsStore.shared,
         loadVolumes: @escaping @Sendable () -> [MountedVolume] = { LocationsViewController.readLocations() }) {
        self.settings = settings
        self.loadVolumes = loadVolumes
        super.init(nibName: nil, bundle: nil)
        settings.addDelegate(self)
    }

    required init?(coder: NSCoder) {
        self.settings = SettingsStore.shared
        self.loadVolumes = { LocationsViewController.readLocations() }
        super.init(coder: coder)
        settings.addDelegate(self)
    }
    
    override func loadView() {
        view = NSView()
        setupUI()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        loadDrives()
        
        // Workspace notifications are only posted on the workspace's own center.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(self, selector: #selector(volumesDidChange(_:)), name: name, object: nil)
        }
    }
    
    deinit {
        loadTask?.cancel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        settings.removeDelegate(self)
    }
    
    var contentHeight: CGFloat {
        let rowHeight = SidebarMetrics.rowHeight
        let rowCount = CGFloat(driveItems.count)
        return rowCount * rowHeight
    }
    
    @objc private func volumesDidChange(_ notification: Notification) {
        Task { @MainActor [weak self] in
            self?.loadDrives()
        }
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
        tableView.menu?.delegate = self
        
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setAccessibilityIdentifier("LocationsTable")
        
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("DrivesColumn"))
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
    
    /// Reads the volumes in the background and then updates the list.
    /// A newer call replaces one that is still running.
    func loadDrives() {
        loadTask?.cancel()
        let loadVolumes = self.loadVolumes
        loadTask = Task { @MainActor [weak self] in
            let volumes = await Task.detached(priority: .userInitiated) { loadVolumes() }.value
            guard let self, !Task.isCancelled else { return }
            self.show(volumes)
        }
    }

    private func show(_ volumes: [MountedVolume]) {
        driveItems = volumes.map { volume in
            SidebarItem(name: volume.name, url: volume.url, icon: NSWorkspace.shared.icon(forFile: volume.url.path),
                        detail: volume.detail, isEjectable: volume.isEjectable)
        }
        tableView.reloadData()

        if !hasLoaded {
            hasLoaded = true
            onInitialLoad?()
        }
    }

    /// Mounted volumes by name, then Google Drive. Blocks, so call it off the main thread.
    private nonisolated static func readLocations() -> [MountedVolume] {
        var locations = MountedVolume.loadAll()

        // Google Drive's folder in the home directory, unless it is mounted as a volume
        if let googleDriveURL = AppConfig.GoogleDrive.homeDirectoryPath,
           FileManager.default.fileExists(atPath: googleDriveURL.path),
           !locations.contains(where: { $0.url.path == googleDriveURL.path || isGoogleDrive($0) }) {
            locations.append(MountedVolume(name: "Google Drive", url: googleDriveURL))
        }

        return locations.sorted { lhs, rhs in
            if isGoogleDrive(lhs) != isGoogleDrive(rhs) { return isGoogleDrive(rhs) }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private nonisolated static func isGoogleDrive(_ volume: MountedVolume) -> Bool {
        volume.name.localizedCaseInsensitiveContains("Google Drive")
    }

    @objc private func tableViewClicked(_ sender: NSTableView) {
        let row = sender.clickedRow
        guard row >= 0, row < driveItems.count else { return }
        let item = driveItems[row]
        
        if let event = NSApp.currentEvent, event.modifierFlags.contains(.command) {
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
         
         // Eject will be added dynamically in menuNeedsUpdate or handled here
         menu.addItem(NSMenuItem.separator())
         menu.addItem(withTitle: "Eject", action: #selector(contextMenuEject(_:)), keyEquivalent: "")
        return menu
    }
    
    @objc private func contextMenuOpen(_ sender: Any) {
         guard let menuItem else { return }
         delegate?.sidebarDidSelectLocation(menuItem.url)
    }

    @objc private func contextMenuOpenInNewTab(_ sender: Any) {
         guard let menuItem else { return }
         if let splitVC = view.window?.contentViewController as? SplitViewController {
             splitVC.openLocationInNewTab(menuItem.url)
         }
    }

    @objc private func contextMenuShowInFinder(_ sender: Any) {
         guard let menuItem else { return }
         NSWorkspace.shared.activateFileViewerSelecting([menuItem.url])
    }
    
    @objc private func contextMenuEject(_ sender: Any) {
        guard let menuItem else { return }
        ejectDrive(item: menuItem)
    }
    
    func ejectDrive(item: SidebarItem) {
        let volume = MountedVolume(name: item.name, url: item.url)
        Task { @MainActor [weak self] in
            let failures = await Task.detached(priority: .userInitiated) { MountedVolume.eject([volume]) }.value
            // Successful ejects also arrive as an unmount notification; this covers the rest.
            self?.loadDrives()
            ErrorPresenter.present(failures: failures, title: "Eject Failed", window: self?.view.window)
        }
    }
    
    @objc private func ejectButtonAction(_ sender: NSButton) {
        let row = sender.tag
        guard row >= 0, row < driveItems.count else { return }
        ejectDrive(item: driveItems[row])
    }
}

extension LocationsViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        return driveItems.count
    }
    
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = driveItems[row]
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

        // Trailing accessory: eject button for removable drives, otherwise free space
        let accessory: NSView?
        if item.isEjectable {
            let ejectButton = HoverButton()
            ejectButton.translatesAutoresizingMaskIntoConstraints = false
            ejectButton.bezelStyle = .texturedRounded
            ejectButton.image = NSImage.mfeSymbol(named: "eject", accessibilityDescription: "Eject")
            ejectButton.isBordered = false
            ejectButton.target = self
            ejectButton.action = #selector(ejectButtonAction(_:))
            ejectButton.tag = row
            ejectButton.widthAnchor.constraint(equalToConstant: 16).isActive = true
            ejectButton.heightAnchor.constraint(equalToConstant: 16).isActive = true
            accessory = ejectButton
        } else if let detail = item.detail {
            let detailLabel = NSTextField(labelWithString: detail)
            detailLabel.font = AppDesignSystem.Typography.captionMonospacedDigits
            detailLabel.textColor = .tertiaryLabelColor
            detailLabel.translatesAutoresizingMaskIntoConstraints = false
            detailLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            accessory = detailLabel
        } else {
            accessory = nil
        }

        var constraints = SidebarMetrics.iconAndLabelConstraints(imageView: imageView, textField: textField, in: cellView, trailingTo: accessory?.leadingAnchor)
        if let accessory {
            cellView.addSubview(accessory)
            constraints += [
                accessory.trailingAnchor.constraint(equalTo: cellView.trailingAnchor, constant: -SidebarMetrics.iconLeading),
                accessory.centerYAnchor.constraint(equalTo: cellView.centerYAnchor)
            ]
        }
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.contentTintColor = .secondaryLabelColor

        NSLayoutConstraint.activate(constraints)
        return cellView
    }
    
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        return SidebarMetrics.rowHeight
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SidebarMetrics.makeRowView()
    }
    
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard dropOperation == .on, row >= 0, row < driveItems.count else { return [] }
        return FileDropTransfer.operation(for: FileDropTransfer.fileURLs(from: info),
                                          destination: driveItems[row].url,
                                          optionKeyHeld: NSEvent.modifierFlags.contains(.option), sourceMask: info.draggingSourceOperationMask)
    }
    
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard dropOperation == .on, row >= 0, row < driveItems.count else { return false }
        let urls = FileDropTransfer.fileURLs(from: info)
        let destination = driveItems[row].url
        let operation = FileDropTransfer.operation(for: urls, destination: destination, optionKeyHeld: NSEvent.modifierFlags.contains(.option), sourceMask: info.draggingSourceOperationMask)
        guard operation != [] else { return false }
        return FileDropTransfer.perform(operation, urls: urls, into: destination, window: view.window)
    }
}

extension LocationsViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
         let row = tableView.clickedRow
         let hasSelection = row >= 0 && row < driveItems.count
         
         menu.item(withTitle: "Open")?.isEnabled = hasSelection
         menu.item(withTitle: "Open in New Tab")?.isEnabled = hasSelection
         menu.item(withTitle: "Show in Finder")?.isEnabled = hasSelection
         
         menuItem = hasSelection ? driveItems[row] : nil
         menu.item(withTitle: "Eject")?.isHidden = menuItem?.isEjectable != true
    }
}

// MARK: - SettingsStoreDelegate
extension LocationsViewController: SettingsStoreDelegate {
    func settingsStoreDidUpdateAccentColor(_ settingsStore: SettingsStoreProtocol) {
        tableView.reloadData()
    }
    
    func settingsStore(_ settingsStore: SettingsStoreProtocol, hiddenFilesStateDidChange isVisible: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, previewPaneVisibilityDidChange isVisible: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, showFileExtensionsDidChange show: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, easySelectDidChange enabled: Bool) {}
}
