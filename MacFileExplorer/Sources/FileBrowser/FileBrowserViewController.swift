import Cocoa
import Quartz

class FileBrowserViewController: NSViewController, NSMenuDelegate, NSGestureRecognizerDelegate, StatusBarDelegate, FileBrowserFilterDelegate, FileBrowserContextMenuDelegate, FileBrowserDragDropDelegate, FileBrowserOutlineCoordinatorDelegate, FileBrowserCollectionCoordinatorDelegate, FileBrowserColumnCoordinatorDelegate, FileBrowserStatusBarCoordinatorDelegate {

    weak var delegate: FileBrowserDelegate?
    
    var settings: SettingsStoreProtocol
    
    // Extracted handlers for reduced VC complexity
    lazy var bannerManager = BannerNotificationManager(view: view, statusBarAnchor: statusBarViewController.view)
    lazy var gestureHandler = FileBrowserGestureHandler()
    lazy var keyboardHandler = FileBrowserKeyboardHandler()

    internal var toolbarViewController: ToolbarViewController!
    internal var statusBarViewController: StatusBarViewController!
    var containerView: NSView! // New container view
    var scrollView: NSScrollView! // For outlineView
    var outlineView: NSOutlineView!
    var collectionView: NSCollectionView? // For icons view
    var collectionViewScrollView: NSScrollView! // For collection view
    var browserView: NSBrowser? // For columns view
    
    private enum BrowserSetupState {
        case idle, preparing, creatingBrowser, ready, failed
    }

    private var browserSetupState: BrowserSetupState = .idle
    private var hasUserResizedNameColumn = false
    /// Width that shows every name in the folder without clipping.
    private var nameColumnContentWidth: CGFloat = 0
    private var lastNavigatedDirectory: URL?

    private func transitionBrowserState(from: BrowserSetupState, to: BrowserSetupState) -> Bool {
        guard browserSetupState == from else { return false }
        browserSetupState = to
#if DEBUG
        debugLog("DEBUG: browserSetupState -> \(to) (transitioned)")
#endif
        return true
    }
    var zoomControlsAllowedByPane = true // Gated by active pane; combined with view mode to show/hide slider.
    var statusBarHeightConstraint: NSLayoutConstraint?
    /// URLs selected just before the items were replaced; see `dataSourceWillReplaceItems`.
    private var selectionToRestore: Set<URL>?
    private var isRestoringSelection = false
    /// Last known free space text for the current volume. Reading it can block on network disks.
    private var diskSpaceText: String?
    private var diskSpaceTask: Task<Void, Never>?
    let folderSizeLoader = FolderSizeLoader()
    // Per-pane preview management
    var previewSplitView: NSSplitView?

    /// Read-only computed property: preview visibility delegates to coordinator (SSOT)
    var previewVisible: Bool {
        return previewPaneCoordinator.isVisible
    }
    
    // Constraint management for view switching
    var activeConstraints: [NSLayoutConstraint] = []

    var dataSource: FileBrowserDataSource!

    // Wrapper properties for DataSource delegation
    var currentDirectory: URL {
        return dataSource.currentDirectory
    }
    
    var rootItem: FileItem? {
        return dataSource.rootItem
    }
    
    var showsHiddenFiles: Bool {
        get { hiddenFilesCoordinator.isVisible }
        set { hiddenFilesCoordinator.isVisible = newValue }
    }
    
    var sortColumn: String {
        get { dataSource.sortColumn }
        set { dataSource.sortColumn = newValue }
    }
    
    var sortAscending: Bool {
        get { dataSource.sortAscending }
        set { dataSource.sortAscending = newValue }
    }
    
    var searchFilter: String? {
        get { dataSource.searchFilter }
        set { dataSource.searchFilter = newValue }
    }
    
    var filterCriteria: FilterCriteria {
        get { dataSource.filterCriteria }
        set { dataSource.filterCriteria = newValue }
    }

    var currentViewMode: ViewMode = .list // Default view mode
    lazy var filterCoordinator = FileBrowserFilterCoordinator(settingsStore: settings)
    let selectionCoordinator = FileBrowserSelectionCoordinator()
    var navigationCoordinator: FileBrowserNavigationCoordinator!
    lazy var viewModeCoordinator = FileBrowserViewModeCoordinator(owner: self)
    lazy var previewPaneCoordinator = FileBrowserPreviewPaneCoordinator(settings: settings)
    lazy var hiddenFilesCoordinator = HiddenFilesVisibilityCoordinator(settingsStore: settings)
    
    // New specialized coordinators
    lazy var outlineCoordinator = FileBrowserOutlineCoordinator()
    lazy var collectionCoordinator = FileBrowserCollectionCoordinator()
    lazy var columnCoordinator = FileBrowserColumnCoordinator()
    lazy var quickLookCoordinator = FileBrowserQuickLookCoordinator()
    lazy var interactionCoordinator = FileBrowserInteractionCoordinator()
    lazy var statusBarCoordinator = FileBrowserStatusBarCoordinator()
    lazy var dragDropCoordinator = FileBrowserDragDropCoordinator()
    
    // Controllers for focused responsibilities
    private var _cachedFilterPanel: FilterPanelViewController?
    var filterPanel: FilterPanelViewController {
        if let existing = _cachedFilterPanel { return existing }
        let panel = FilterPanelViewController(currentFilter: filterCoordinator.getFilterCriteria()) { [weak self] newFilter in
            self?.filterCoordinator.applyFilterCriteria(newFilter)
        }
        _cachedFilterPanel = panel
        return panel
    }
    
    lazy var displayController = FileBrowserDisplayController(viewController: self)
    lazy var uiSetupController = FileBrowserUISetupController(viewController: self)
    lazy var contextMenuProvider: FileBrowserContextMenuProvider = {
        let provider = FileBrowserContextMenuProvider(settings: settings)
        provider.delegate = self
        return provider
    }()
    lazy var stateHandler = FileBrowserStateHandler(viewController: self)
    lazy var actionHandler = FileBrowserActionHandler(viewController: self)
    
    lazy var dragDropHandler: FileBrowserDragDropHandler = {
        return FileBrowserDragDropHandler(delegate: self)
    }()
    
    // Zoom & Layout
    var zoomLevel: Double = 1.0
    
    // Helpers
    /// Locale-aware "21 Jul 2026, 01:14"-style dates for list columns.
    let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMMyjmm")
        return formatter
    }()

    // Click tracking is now managed by interactionCoordinator

    var currentPath: String {
        return currentDirectory.path
    }

    lazy var fileOperationsManager: FileOperationsManager = {
        return FileOperationsManager(delegate: self)
    }()

    // MARK: - Validation Wrappers (to be used by extensions)
    
    func isValidDestination(_ destination: URL, for urls: [URL]) -> Bool {
        return fileOperationsManager.isValidDestination(destination, for: urls)
    }
    
    func preferredDragOperation(from info: NSDraggingInfo) -> FileOperationType? {
        return fileOperationsManager.preferredDragOperation(from: info)
    }

    init(settings: SettingsStoreProtocol = SettingsStore.shared) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
        commonInit()
    }
    
    required init?(coder: NSCoder) {
        self.settings = SettingsStore.shared
        super.init(coder: coder)
        commonInit()
    }
    
    private func commonInit() {
        // Start at startup folder from settings, or default to home directory
        let startupPath = settings.startupFolder ?? NSHomeDirectory()
        let startUrl = URL(fileURLWithPath: startupPath)
        
        self.dataSource = FileBrowserDataSource(currentDirectory: startUrl, settings: settings)
        self.dataSource.delegate = self

        navigationCoordinator = FileBrowserNavigationCoordinator()
        navigationCoordinator.delegate = self
        selectionCoordinator.delegate = self
        
        // Setup preview pane coordinator delegate
        previewPaneCoordinator.delegate = stateHandler

        // Setup hidden files coordinator delegate
        hiddenFilesCoordinator.delegate = stateHandler

        // The coordinator initializes from settings in its init, where didSet doesn't
        // fire, so the persisted state must be pushed to the data source explicitly.
        dataSource.applyInitialHiddenFilesState(hiddenFilesCoordinator.isVisible)

        // Setup new coordinators
        outlineCoordinator.delegate = self
        outlineCoordinator.selectionCoordinator = selectionCoordinator
        outlineCoordinator.dragDropHandler = dragDropHandler
        
        collectionCoordinator.delegate = self
        collectionCoordinator.selectionCoordinator = selectionCoordinator
        collectionCoordinator.dragDropHandler = dragDropHandler
        
        columnCoordinator.delegate = self
        columnCoordinator.selectionCoordinator = selectionCoordinator
        columnCoordinator.dragDropHandler = dragDropHandler
        
        quickLookCoordinator.delegate = actionHandler
        interactionCoordinator.delegate = actionHandler
        statusBarCoordinator.delegate = self
        dragDropCoordinator.dragDropHandler = dragDropHandler
        
        // Load default view & sort (search remains nil)
        currentViewMode = settings.defaultViewMode
        
        let defaultSort = settings.defaultSortColumn
        if !defaultSort.isEmpty {
            self.dataSource.sortColumn = defaultSort
        }
        self.dataSource.sortAscending = settings.defaultSortAscending

        filterCoordinator.delegate = self
        filterCoordinator.initialize()
        filterCriteria = filterCoordinator.getFilterCriteria()
        
        // Register as delegate
        settings.addDelegate(stateHandler)
    }

    deinit {
        settings.removeDelegate(stateHandler)
        NotificationCenter.default.removeObserver(self)
        diskSpaceTask?.cancel()
    }

    @objc private func handleColumnDidResize(_ notification: Notification) {
        // The header names a column only while the user drags its edge, so sizing done in
        // code or by the window does not count.
        guard let header = outlineView.headerView, header.resizedColumn >= 0 else { return }
        if let column = notification.userInfo?["NSTableColumn"] as? NSTableColumn,
           column.identifier.rawValue == AppConfig.ColumnID.name {
            hasUserResizedNameColumn = true
        }
    }

    override func loadView() {
        let root = RootFileBrowserView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        root.dropDelegate = dragDropCoordinator
        view = root
        setupUI()
        navigationCoordinator.loadDirectory(currentDirectory)
        // Initial toolbar state sync
        toolbarViewController.updatePreviewPaneDisplay(showing: previewPaneCoordinator.isVisible)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(outlineView) // Make outlineView the first responder
    }

    override func keyDown(with event: NSEvent) {
        if !keyboardHandler.handleKeyDown(event) {
            super.keyDown(with: event)
        }
    }

    func openSelection() {
        let items = selectionCoordinator.selectedItems()
        guard let item = items.first, items.count == 1 else { return }

        openItem(item)
    }

    func openItem(_ item: FileItem) {
        if item.isDirectory {
            navigationCoordinator.loadDirectory(item.url)
        } else {
            FileBrowserActionHelper.openFile(item.url)
        }
    }
    
    func duplicateSelection() {
        let items = selectionCoordinator.selectedItems()
        guard !items.isEmpty else { return }
        
        fileOperationsManager.duplicate(items.map(\.url))
    }

    private func setupUI() {
        // Delegate UI setup to specialized controller
        uiSetupController.setupUI()
        
        statusBarCoordinator.statusBarViewController = statusBarViewController
        statusBarCoordinator.updateZoomControlVisibility()
        
        // Setup column visibility and context menu
        var columnVisibility = settings.columnVisibility
        if columnVisibility.isEmpty {
            columnVisibility = AppConfig.ColumnID.defaultVisibility
            settings.columnVisibility = columnVisibility
        }
        applyColumnVisibility(columnVisibility)
        outlineView.headerView?.menu = contextMenuProvider.createColumnVisibilityMenu(columns: outlineView.tableColumns)
        outlineView.menu = contextMenuProvider.createContextMenu()
        
        // Display initial view mode
        viewModeCoordinator.displayFiles(for: currentViewMode)
        
        // Update toolbar display
        toolbarViewController?.updateViewModeDisplay(for: currentViewMode)
        syncSortDisplay()
        
        // Set handler delegates once during setup (avoid reassigning on every event)
        keyboardHandler.delegate = actionHandler
        gestureHandler.delegate = actionHandler

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleColumnDidResize(_:)),
            name: NSTableView.columnDidResizeNotification,
            object: outlineView
        )

        updateFilterIndicator()
        applyStatusBarVisibility()
    }

    func applyStatusBarVisibility() {
        guard isViewLoaded else { return }
        let isVisible = settings.showStatusBar
        guard statusBarViewController.view.isHidden == isVisible else { return }
        statusBarViewController.view.isHidden = !isVisible
        statusBarHeightConstraint?.constant = isVisible ? StatusBarViewController.height : 0
    }

    private func updateFilterIndicator() {
        toolbarViewController?.updateFilterDisplay(isActive: filterCriteria.isActive)
    }

    func applyColumnVisibility(_ visibility: [String: Bool]) {
        for column in outlineView.tableColumns {
            let id = column.identifier.rawValue
            if id == AppConfig.ColumnID.name {
                column.isHidden = false
                continue
            }
            let shouldShow = visibility[id] ?? true
            column.isHidden = !shouldShow
        }
        fillWidthWithNameColumn()
    }

    func createContextMenu() -> NSMenu {
        return contextMenuProvider.createContextMenu()
    }

    func createHeaderColumnsMenu() -> NSMenu {
        return contextMenuProvider.createColumnVisibilityMenu(columns: outlineView.tableColumns)
    }

    // Update preview pane with a newly selected file or clear if nil/multiple
    func updatePreviewPane(with file: FileItem?) {
        previewPaneCoordinator.updatePreviewPane(with: file)
    }

    @objc func handleBrowserDoubleClick(_ sender: NSBrowser) {
        guard let browserView = browserView else { return }
        let selectedColumn = browserView.selectedColumn
        let selectedRow = browserView.selectedRow(inColumn: selectedColumn)
        
        guard selectedRow >= 0 else { return }
        
        interactionCoordinator.recordClick(row: selectedRow)
        handleDoubleClick(at: selectedRow)
    }
    
    @objc func handleCollectionViewDoubleClick(_ sender: NSClickGestureRecognizer) {
        gestureHandler.handleCollectionViewDoubleClick(sender)
    }
    
    func refreshCurrentDirectory() {
        debugLog("Refreshing current directory")
        dataSource.reload()
    }

    func toggleQuickLook() {
        quickLookCoordinator.toggleQuickLook()
    }

    func dragSourceFileBrowser(from info: NSDraggingInfo) -> FileBrowserViewController? {
        guard let responder = info.draggingSource as? NSResponder else { return nil }
        var current: NSResponder? = responder
        while let c = current {
            if let vc = c as? FileBrowserViewController { return vc }
            current = c.nextResponder
        }
        return nil
    }

    func updateStatusBarDisplay(selectedCount: Int, totalSize: Int64) {
        let diskSpace = diskSpaceText
        statusBarCoordinator.updateFileInformation(selectedCount: selectedCount, totalSize: totalSize, itemCount: dataSource.numberOfItems, diskSpace: diskSpace ?? "—")
        delegate?.fileBrowser(self, didUpdateSelection: selectedCount, totalSize: totalSize)
        delegate?.fileBrowser(self, didUpdateDiskSpace: diskSpace)
    }

    /// Reads the free space in the background and shows it when it arrives.
    private func refreshDiskSpace() {
        let directory = currentDirectory
        diskSpaceTask?.cancel()
        diskSpaceTask = Task { @MainActor [weak self] in
            let text = await Task.detached(priority: .utility) {
                FileBrowserActionHelper.formatDiskSpace(FileBrowserActionHelper.getAvailableDiskSpace(for: directory))
            }.value
            guard !Task.isCancelled, let self, self.diskSpaceText != text else { return }
            self.diskSpaceText = text
            self.selectionCoordinator.updateStatusBar()
        }
    }

    func showError(_ message: String) {
        bannerManager.showError(message)
    }
    
    func showInfo(_ message: String) {
        bannerManager.showInfo(message)
    }

    @objc func outlineViewDoubleClicked(_ sender: Any) {
        let clickedRow = outlineView.clickedRow
        guard clickedRow >= 0 else { return }
        
        interactionCoordinator.recordClick(row: clickedRow)
        handleDoubleClick(at: clickedRow)
    }

    func handleDoubleClick(at row: Int) {
        switch currentViewMode {
        case .list:
            guard let item = outlineView.item(atRow: row) as? FileItem else { return }
            interactionCoordinator.handleDoubleClick(on: item)
        case .icons, .windowsList:
            guard let item = rootItem?.children?.safe(at: row) else { return }
            interactionCoordinator.handleDoubleClick(on: item)
        case .columns:
            guard let browserView = browserView else { return }
            let selectedColumn = browserView.selectedColumn
            guard selectedColumn >= 0,
                  let parentItem = fileItemForColumn(selectedColumn),
                  let children = parentItem.children,
                  row < children.count else { return }
            interactionCoordinator.handleDoubleClick(on: children[row])
        }
    }

    // MARK: - Public Methods

    func toggleHiddenFilesState() {
        hiddenFilesCoordinator.toggleVisibility()
    }
    func showsHiddenFilesState() -> Bool {
        return isShowingHiddenFiles()
    }

    func isShowingHiddenFiles() -> Bool {
        return showsHiddenFiles
    }
    
    func setFilter(_ criteria: FilterCriteria) {
        filterCoordinator.applyFilterCriteria(criteria)
    }
    
    func clearFilters() {
        filterCoordinator.clearFilters()
    }
    
    func showFilterPanel() {
        presentAsSheet(filterPanel)
    }
    func goBack() {
        navigationCoordinator.goBack()
    }

    func goForward() {
        navigationCoordinator.goForward()
    }

    func navigateToURL(_ url: URL) {
        // Validate URL before navigation
        guard url.isFileURL else {
            showError("Invalid URL")
            return
        }

        // Check for path traversal attacks on the raw path; resolution below would
        // silently collapse ".." components, so this must run before resolving.
        let rawPath = url.path
        if rawPath.contains("/../") || rawPath.hasPrefix("..") || rawPath.hasSuffix("/..") {
            showError("Invalid path: path traversal detected")
            return
        }

        let resolvedURL = url.resolvingSymlinksInPath()

        // For sandboxed builds, check permissions
        let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        if isSandboxed {
            if !PermissionsManager.shared.hasGrantedDirectory(resolvedURL) {
                showError("Access denied: You don't have permission to open this folder")
                return
            }
        }

        navigationCoordinator.loadDirectory(resolvedURL)
    }

    // MARK: - Public Actions

    func cutSelection() {
        contextMenuCut(self)
    }

    func copySelection() {
        contextMenuCopy(self)
    }

    func pasteSelection() {
        contextMenuPaste(self)
    }
}

// MARK: - Edit menu

/// The standard Edit commands. They arrive through the responder chain, so a focused text
/// field or the terminal handles them first and only a focused pane acts on files.
extension FileBrowserViewController: NSMenuItemValidation {
    @objc func cut(_ sender: Any?) { cutSelection() }
    @objc func copy(_ sender: Any?) { copySelection() }
    @objc func paste(_ sender: Any?) { pasteSelection() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(cut(_:)), #selector(copy(_:)):
            return !selectionCoordinator.selectedItems().isEmpty
        case #selector(paste(_:)):
            return NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        default:
            return true
        }
    }
}

// MARK: - Column Auto-Sizing

extension FileBrowserViewController {
    /// Resizes the Name column to fit the widest filename in the current directory,
    /// including the file icon and outline indentation, so nothing is clipped on load.
    func autoSizeNameColumn() {
        guard !hasUserResizedNameColumn,
              currentViewMode == .list,
              outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(AppConfig.ColumnID.name)) != nil
        else { return }

        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let iconWidth: CGFloat = 16   // NSImageView width from createCell
        let iconGap: CGFloat   = 6    // gap between icon and textField
        let cellPadding: CGFloat = 8  // leading and trailing padding, including the row inset
        let disclosureWidth: CGFloat = 16 // disclosure triangle per level

        var maxWidth: CGFloat = 0
        let rowCount = outlineView.numberOfRows
        let showExtensions = settings.showFileExtensions

        for row in 0..<rowCount {
            guard let item = outlineView.item(atRow: row) as? FileItem else { continue }
            let level = CGFloat(outlineView.level(forRow: row))
            let name = item.displayName(showExtensions: showExtensions)
            let textWidth = (name as NSString).size(withAttributes: attributes).width
            let totalWidth = cellPadding + disclosureWidth * (level + 1) + iconWidth + iconGap + textWidth + cellPadding
            if totalWidth > maxWidth { maxWidth = totalWidth }
        }

        nameColumnContentWidth = maxWidth
        fillWidthWithNameColumn()
    }

    /// Gives the Name column whatever width the other columns leave free, so the list always
    /// spans the pane. Stops once the user has chosen a width.
    func fillWidthWithNameColumn() {
        guard !hasUserResizedNameColumn, let outlineView, let clipView = outlineView.enclosingScrollView?.contentView,
              let nameColumn = outlineView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(AppConfig.ColumnID.name))
        else { return }
        let others = outlineView.tableColumns.filter { !$0.isHidden && $0 !== nameColumn }.reduce(CGFloat(0)) { $0 + $1.width }
        let width = max(nameColumn.minWidth, nameColumnContentWidth, clipView.bounds.width - others - 12)
        if nameColumn.width != width { nameColumn.width = width }
    }
}

// MARK: - NSOutlineView delegate/dataSource moved to FileBrowserViewController+Outline.swift

// MARK: - NSCollectionView delegate/dataSource moved to FileBrowserViewController+Collection.swift

// MARK: - NSBrowserDelegate / Root drop handling moved to FileBrowserViewController+Columns.swift

// QLPreviewPanelDataSource / QLPreviewPanelDelegate removed - handled by FileBrowserQuickLookCoordinator

// MARK: - FileBrowserDataSourceDelegate

extension FileBrowserViewController: FileBrowserDataSourceDelegate {
    func dataSourceWillReplaceItems(_ dataSource: FileBrowserDataSource) {
        // Keep the first capture: a load can replace the items more than once before it shows them.
        guard selectionToRestore == nil else { return }
        selectionToRestore = Set(selectionCoordinator.selectedItems(includeClickedRowFallback: false).map(\.url))
    }

    func dataSource(_ dataSource: FileBrowserDataSource, didLoadItems items: [FileItem]) {
        let previousSelection = selectionToRestore ?? []
        selectionToRestore = nil

        let isNewDirectory = lastNavigatedDirectory?.path != dataSource.currentDirectory.path
        lastNavigatedDirectory = dataSource.currentDirectory
        if isNewDirectory { folderSizeLoader.cancelAll() }

        reloadItemViews(items, selecting: previousSelection, keepingScrollPosition: !isNewDirectory)

        if isNewDirectory {
            autoSizeNameColumn()
            syncSortDisplay() // the folder may have its own stored sort
            delegate?.directoryDidChange(self, to: dataSource.currentDirectory.path)
        }
        refreshDiskSpace()
        selectionCoordinator.updateStatusBar()
    }

    func dataSourceDidClearItems(_ dataSource: FileBrowserDataSource) {
        selectionToRestore = nil
        folderSizeLoader.cancelAll()
        reloadItemViews([], selecting: [], keepingScrollPosition: false)
        previewPaneCoordinator.updatePreviewPane(with: nil)
        selectionCoordinator.updateStatusBar()
    }

    func dataSource(_ dataSource: FileBrowserDataSource, didFailToLoad error: Error) {
        showError(error.localizedDescription)
    }

    /// Reloads the visible view and selects the same files again, wherever they are now.
    private func reloadItemViews(_ items: [FileItem], selecting urls: Set<URL>, keepingScrollPosition: Bool) {
        isRestoringSelection = true
        defer { isRestoringSelection = false }

        var restoredCount = 0
        // The list is reloaded in every mode, because switching back to it expects current rows.
        let outlineOrigin = scrollView?.contentView.bounds.origin ?? .zero
        outlineView.reloadData()
        if currentViewMode == .list {
            var rows = IndexSet()
            for row in 0..<outlineView.numberOfRows {
                if let item = outlineView.item(atRow: row) as? FileItem, urls.contains(item.url) { rows.insert(row) }
            }
            restoredCount = rows.count
            if rows != outlineView.selectedRowIndexes {
                outlineView.selectRowIndexes(rows, byExtendingSelection: false)
            }
        } else {
            outlineView.deselectAll(nil)
        }
        scroll(scrollView, to: keepingScrollPosition ? outlineOrigin : nil)

        switch currentViewMode {
        case .list:
            break
        case .icons, .windowsList:
            let origin = collectionViewScrollView?.contentView.bounds.origin ?? .zero
            collectionView?.reloadData()
            let paths = items.enumerated().filter { urls.contains($0.element.url) }.map { IndexPath(item: $0.offset, section: 0) }
            restoredCount = paths.count
            collectionView?.selectionIndexPaths = Set(paths)
            scroll(collectionViewScrollView, to: keepingScrollPosition ? origin : nil)
        case .columns:
            browserView?.loadColumnZero()
        }

        // The preview must not keep showing a file that is no longer selected.
        if restoredCount != urls.count {
            let selected = selectionCoordinator.selectedItems(includeClickedRowFallback: false)
            previewPaneCoordinator.updatePreviewPane(with: selected.count == 1 ? selected.first : nil)
        }
    }

    /// Scrolls to `origin`, or to the top if it is nil. The top lies above zero in a list,
    /// because the column header floats over the rows.
    private func scroll(_ scrollView: NSScrollView?, to origin: NSPoint?) {
        guard let scrollView else { return }
        let top = NSPoint(x: 0, y: -scrollView.contentView.contentInsets.top)
        scrollView.contentView.scroll(to: origin ?? top)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Whether views are being put back in order in code, which must not look like user activity.
    var isUpdatingViews: Bool { isRestoringSelection }
}

// MARK: - FileBrowserContextMenuDelegate
extension FileBrowserViewController {
    func performFileOperation(_ operation: FileOperationType, items: [URL], destination: URL?) {
        performFileOperation(operation, items: items, destination: destination, sourcePane: nil)
    }
    
    func getAllFolders() -> [URL] {
        // Return potentially relevant folders for move/copy
        return [FileManager.default.homeDirectoryForCurrentUser]
    }

    func getCurrentDirectory() -> URL {
        return currentDirectory
    }
    
    func getSelectedItems() -> [FileItem] {
        return selectionCoordinator.selectedItems()
    }
    
    func reloadBrowserData() {
        refreshCurrentDirectory()
    }
    
    func setFilterCriteria(_ criteria: FilterCriteria) {
        filterCriteria = criteria
        updateFilterIndicator()
    }

    func refreshDirectory() {
        refreshCurrentDirectory()
    }

    func registerUndo(_ record: FileOperationService.UndoRecord, actionName: String) {
        fileOperationsManager.registerUndo(record, actionName: actionName)
    }

    func columnVisibilityDidChange() {
        applyColumnVisibility(settings.columnVisibility)
        outlineView.headerView?.menu = createHeaderColumnsMenu()
    }

    func openFile(_ url: URL, withApplication: URL?) {
        if let appURL = withApplication {
            FileBrowserActionHelper.openFile(url, withApplication: appURL)
        } else {
            FileBrowserActionHelper.openFile(url)
        }
    }

    func openInNewTab(url: URL) {
        delegate?.openInNewTab(url: url)
    }

    func addToFavorites(item: FileItem) {
        delegate?.fileBrowserDidRequestAddToFavorites(self, item: item)
    }

    func openInTerminal() {
        delegate?.toolbarDidRequestOpenInTerminal(from: self)
    }

    func closePane() {
        delegate?.fileBrowserDidRequestClosePane(self)
    }

    func getOutlineView() -> NSOutlineView? {
        return outlineView
    }

    func getView() -> NSView {
        return view
    }
}

// MARK: - FileBrowserDragDropDelegate
// Note: Methods implemented directly in main class body; extension conforms to protocol only
extension FileBrowserViewController {}
