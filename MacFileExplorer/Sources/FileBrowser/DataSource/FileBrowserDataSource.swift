import Cocoa

@MainActor
protocol FileBrowserDataSourceDelegate: AnyObject {
    /// Called just before the visible items change. Views that select by position must read
    /// their selection here, because positions mean something else afterwards.
    func dataSourceWillReplaceItems(_ dataSource: FileBrowserDataSource)
    func dataSource(_ dataSource: FileBrowserDataSource, didLoadItems items: [FileItem])
    func dataSource(_ dataSource: FileBrowserDataSource, didFailToLoad error: Error)
    /// The old folder's items no longer apply and nothing has replaced them (slow or failed load).
    func dataSourceDidClearItems(_ dataSource: FileBrowserDataSource)
}

extension FileBrowserDataSourceDelegate {
    func dataSourceWillReplaceItems(_ dataSource: FileBrowserDataSource) {}
    func dataSourceDidClearItems(_ dataSource: FileBrowserDataSource) {}
}

@MainActor
class FileBrowserDataSource {
    
    // MARK: - Properties
    
    weak var delegate: FileBrowserDataSourceDelegate?
    
    /// Injected settings store for folder sort preferences
    private let settings: SettingsStoreProtocol
    
    private(set) var currentDirectory: URL
    private(set) var rootItem: FileItem?
    private var loadGeneration: Int = 0
    private var loadTask: Task<Void, Never>?
    private var sortTask: Task<Void, Never>?
    private var slowLoadTask: Task<Void, Never>?
    private var unfilteredItems: [FileItem] = []
    private var isUpdatingSilently = false
    private var fileSystemMonitor: FileSystemMonitor?
    private var monitoredURL: URL?
    private var liveRefreshDebounceTask: Task<Void, Never>?
    private var firstPendingChange: Date?

    /// Quiet period before a live refresh, and the longest a busy folder can postpone one.
    private static let refreshDebounce: TimeInterval = 0.25
    private static let refreshMaximumWait: TimeInterval = 2
    /// How long the previous folder may stay on screen while the next one loads.
    private static let slowLoadDelayNanoseconds: UInt64 = 150_000_000
    /// Larger folders are sorted off the main thread.
    private static let backgroundSortThreshold = 500

    var showsHiddenFiles: Bool = false {
        didSet { 
            if !isUpdatingSilently && oldValue != showsHiddenFiles { reload() } 
        }
    }
    
    var sortColumn: String = AppConfig.ColumnID.name {
        didSet { 
            if !isUpdatingSilently && oldValue != sortColumn { sortItems() } 
        }
    }
    
    var sortAscending: Bool = true {
        didSet { 
            if !isUpdatingSilently && oldValue != sortAscending { sortItems() } 
        }
    }
    
    var searchFilter: String? {
        didSet { 
            if !isUpdatingSilently && oldValue != searchFilter { applySearchFilter() } 
        }
    }
    
    var filterCriteria: FilterCriteria = FilterCriteria() {
        didSet { 
            if !isUpdatingSilently { applySearchFilter() } 
        }
    }
    
    // MARK: - Init
    
    init(currentDirectory: URL, settings: SettingsStoreProtocol = SettingsStore.shared) {
        self.currentDirectory = currentDirectory
        self.settings = settings
    }
    
    // MARK: - Data Loading

    /// Applies persisted hidden-files state without triggering a reload.
    /// Used during controller setup, before the initial directory load happens.
    func applyInitialHiddenFilesState(_ showsHidden: Bool) {
        isUpdatingSilently = true
        showsHiddenFiles = showsHidden
        isUpdatingSilently = false
    }

    func navigate(to url: URL) {
        // By path: the same folder can arrive with or without a trailing slash.
        let isNewDirectory = url.path != currentDirectory.path
        currentDirectory = url

        isUpdatingSilently = true
        searchFilter = nil
        isUpdatingSilently = false

        // From here on `currentDirectory` is the new folder, so the old folder's items must
        // not stay reachable: paste and drop would target one folder while showing another.
        if isNewDirectory { discardItems() }
        loadData()
    }

    func reload() {
        loadData()
    }

    private func handleFileSystemChange() {
        let now = Date()
        let first = firstPendingChange ?? now
        firstPendingChange = first
        let remaining = Self.refreshMaximumWait - now.timeIntervalSince(first)
        let delay = max(0, min(Self.refreshDebounce, remaining))

        liveRefreshDebounceTask?.cancel()
        liveRefreshDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.firstPendingChange = nil
            self.reload()
        }
    }

    /// Everything a load produces off the main thread.
    private struct LoadOutcome: @unchecked Sendable {
        var directory: URL
        var item: FileItem?
        var error: Error?
        var monitor: FileSystemMonitor?
    }

    private func loadData() {
        isUpdatingSilently = true
        applyStoredSortPreferences()
        isUpdatingSilently = false

        let url = currentDirectory
        let showsHidden = showsHiddenFiles
        let column = sortColumn
        let ascending = sortAscending
        let needsMonitor = monitoredURL != url
        let onChange: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in self?.handleFileSystemChange() }
        }

        loadTask?.cancel()
        sortTask?.cancel()
        let generation = nextLoadGeneration()

        loadTask = Task { [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                Self.load(url, showsHidden: showsHidden, column: column, ascending: ascending, onChange: needsMonitor ? onChange : nil)
            }.value
            guard !Task.isCancelled, let self, self.isCurrentLoad(generation) else { return }
            self.finishLoad(outcome, requested: url, column: column, ascending: ascending)
        }
    }

    nonisolated private static func load(_ url: URL, showsHidden: Bool, column: String, ascending: Bool,
                                         onChange: (@Sendable () -> Void)?) -> LoadOutcome {
        let directory = googleDrivePreferredRoot(for: url) ?? url
        guard directory == url else { return LoadOutcome(directory: directory) }

        // Start watching before listing, so a change in between is not missed.
        let monitor = onChange.map { FileSystemMonitor(url: url, callback: $0) }
        let item = FileItem(url: url)
        var message: String?
        let success = item.loadChildren(showsHiddenFiles: showsHidden, errorHandler: { message = $0 })
        if !success, message == nil {
            message = FileManager.default.fileExists(atPath: url.path)
                ? "Unable to open '\(url.lastPathComponent)'."
                : "The folder '\(url.lastPathComponent)' could not be found or is unavailable."
        }
        if let message {
            let error = NSError(domain: "FileBrowserDataSource", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
            return LoadOutcome(directory: url, error: error)
        }
        if var children = item.children {
            sortItemsList(&children, by: column, ascending: ascending)
            item.children = children
        }
        return LoadOutcome(directory: url, item: item, monitor: monitor)
    }

    private func finishLoad(_ outcome: LoadOutcome, requested url: URL, column: String, ascending: Bool) {
        if outcome.directory != url {
            // Google Drive shows "My Drive" in place of its mount point.
            currentDirectory = outcome.directory
            loadData()
            return
        }
        slowLoadTask?.cancel()

        guard let item = outcome.item else {
            fileSystemMonitor = nil
            monitoredURL = nil
            discardItems()
            slowLoadTask?.cancel()
            delegate?.dataSourceDidClearItems(self)
            if let error = outcome.error { delegate?.dataSource(self, didFailToLoad: error) }
            return
        }
        if let monitor = outcome.monitor {
            fileSystemMonitor = monitor
            monitoredURL = url
        }

        delegate?.dataSourceWillReplaceItems(self)
        rootItem = item
        unfilteredItems = item.children ?? []
        publishItems()
        // The sort may have been changed while the folder was loading.
        if column != sortColumn || ascending != sortAscending { sortItems() }
    }

    private func discardItems() {
        delegate?.dataSourceWillReplaceItems(self)
        rootItem = nil
        unfilteredItems = []
        slowLoadTask?.cancel()
        slowLoadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.slowLoadDelayNanoseconds)
            guard !Task.isCancelled, let self, self.rootItem == nil else { return }
            self.delegate?.dataSourceDidClearItems(self)
        }
    }

    // MARK: - Sorting & Filtering
    
    private func applyStoredSortPreferences() {
        if let stored = settings.folderSortPreferences[currentDirectory.path] {
            let parts = stored.components(separatedBy: "|")
            if parts.count >= 2, !parts[0].isEmpty {
                self.sortColumn = parts[0]
                self.sortAscending = (parts[1] == "asc")
            }
        }
    }
    
    /// Applies both halves of a sort at once, so the items are sorted only once.
    func setSort(column: String, ascending: Bool) {
        guard column != sortColumn || ascending != sortAscending else { return }
        isUpdatingSilently = true
        sortColumn = column
        sortAscending = ascending
        isUpdatingSilently = false
        sortItems()
    }

    private static let maximumSortPreferences = 500

    /// Remembers this folder's sort as `column|asc|time`. The time decides which entries to
    /// drop once the table is full; entries written before it was stored count as oldest.
    func persistSortPreferences() {
        var prefs = settings.folderSortPreferences
        prefs[currentDirectory.path] = "\(sortColumn)|\(sortAscending ? "asc" : "desc")|\(Int(Date().timeIntervalSince1970))"
        let excess = prefs.count - Self.maximumSortPreferences
        if excess > 0 {
            func savedAt(_ value: String) -> Int {
                let parts = value.components(separatedBy: "|")
                return parts.count > 2 ? Int(parts[2]) ?? 0 : 0
            }
            let oldest = prefs.filter { $0.key != currentDirectory.path }.sorted { savedAt($0.value) < savedAt($1.value) }
            for entry in oldest.prefix(excess) { prefs.removeValue(forKey: entry.key) }
        }
        settings.folderSortPreferences = prefs
    }

    /// Strict weak ordering that sorts items without a date last in both directions
    /// (returning `false` whenever a date was missing made the comparator inconsistent).
    nonisolated private static func isOrdered(_ lhs: Date?, before rhs: Date?, ascending: Bool) -> Bool {
        switch (lhs, rhs) {
        case let (a?, b?): return ascending ? a < b : a > b
        case (_?, nil): return true
        default: return false
        }
    }

    nonisolated static func compareItems(_ item1: FileItem, _ item2: FileItem, sortColumn: String, sortAscending: Bool) -> Bool {
        switch sortColumn {
        case AppConfig.ColumnID.name:
            let result = item1.name.safeLocalizedCompare(item2.name)
            return sortAscending ? (result == .orderedAscending) : (result == .orderedDescending)
        case AppConfig.ColumnID.size:
            if item1.isDirectory != item2.isDirectory { return item1.isDirectory }
            return sortAscending ? item1.size < item2.size : item1.size > item2.size
        case AppConfig.ColumnID.dateModified:
            return Self.isOrdered(item1.modificationDate, before: item2.modificationDate, ascending: sortAscending)
        case AppConfig.ColumnID.dateCreated:
            return Self.isOrdered(item1.creationDate, before: item2.creationDate, ascending: sortAscending)
        case AppConfig.ColumnID.type:
            return sortAscending ? item1.kind < item2.kind : item1.kind > item2.kind
        default:
            return false
        }
    }

    nonisolated static func sortItemsList(_ items: inout [FileItem], by sortColumn: String, ascending: Bool) {
        if sortColumn == AppConfig.ColumnID.type {
            for item in items {
                _ = item.kind
            }
        }
        items.sort { compareItems($0, $1, sortColumn: sortColumn, sortAscending: ascending) }

        for item in items {
            if item.isDirectory, var subChildren = item.children {
                sortItemsList(&subChildren, by: sortColumn, ascending: ascending)
                item.children = subChildren
            }
        }
    }

    private func sortItems() {
        sortTask?.cancel()
        let column = sortColumn
        let ascending = sortAscending

        guard unfilteredItems.count > Self.backgroundSortThreshold else {
            var sorted = unfilteredItems
            Self.sortItemsList(&sorted, by: column, ascending: ascending)
            replaceUnfilteredItems(with: sorted)
            return
        }

        let items = unfilteredItems
        let generation = loadGeneration
        sortTask = Task { [weak self] in
            let sorted = await Task.detached(priority: .userInitiated) { () -> [FileItem] in
                var copy = items
                Self.sortItemsList(&copy, by: column, ascending: ascending)
                return copy
            }.value
            guard !Task.isCancelled, let self, self.isCurrentLoad(generation) else { return }
            self.replaceUnfilteredItems(with: sorted)
        }
    }

    private func replaceUnfilteredItems(with items: [FileItem]) {
        guard rootItem != nil else { return }
        delegate?.dataSourceWillReplaceItems(self)
        unfilteredItems = items
        publishItems()
    }

    private func applySearchFilter() {
        guard rootItem != nil else { return }
        delegate?.dataSourceWillReplaceItems(self)
        publishItems()
    }

    /// Search and filters narrow the loaded folder. They never change what is loaded, so
    /// clearing them always brings every item back.
    private func publishItems() {
        guard let rootItem else { return }
        let search = searchFilter ?? ""
        let criteria = filterCriteria
        let visible = search.isEmpty && !criteria.isActive ? unfilteredItems : unfilteredItems.filter { item in
            (search.isEmpty || item.name.localizedCaseInsensitiveContains(search)) && (!criteria.isActive || criteria.matches(item))
        }
        rootItem.children = visible
        delegate?.dataSource(self, didLoadItems: visible)
    }

    // MARK: - Helpers
    
    nonisolated private static func googleDrivePreferredRoot(for url: URL) -> URL? {
        let fileManager = FileManager.default
        let candidates = [url, url.resolvingSymlinksInPath()]

        for candidate in candidates {
            let lastComponent = candidate.lastPathComponent
            let path = candidate.path

            // If already at "My Drive", don't redirect
            if lastComponent == AppConfig.GoogleDrive.myDriveComponent { continue }

            // Check if this is a Google Drive path that needs redirection
            let isGoogleDriveCandidate = path.contains("Google Drive") ||
                                         path.contains("GoogleDrive") ||
                                         path == AppConfig.GoogleDrive.legacyVolumePath ||
                                         AppConfig.GoogleDrive.volumeNames.contains(lastComponent)
            
            guard isGoogleDriveCandidate else { continue }

            // Strategy 1: Try to find "My Drive" as a subdirectory
            let myDrive = candidate.appendingPathComponent(AppConfig.GoogleDrive.myDriveComponent)
            if fileManager.fileExists(atPath: myDrive.path) {
                debugLog("✅ Found My Drive at: \(myDrive.path)")
                return myDrive
            }

            // Strategy 2: Check if the candidate itself is a valid Google Drive mount
            // (some versions mount directly without subdirectories)
            if fileManager.fileExists(atPath: candidate.path) {
                // Verify it's actually accessible
                let isReadable = fileManager.isReadableFile(atPath: candidate.path)
                if isReadable {
                    debugLog("✅ Found Google Drive mount at: \(candidate.path)")
                    return candidate
                }
            }
        }
        
        return nil
    }

    private func nextLoadGeneration() -> Int {
        loadGeneration += 1
        return loadGeneration
    }

    private func isCurrentLoad(_ generation: Int) -> Bool {
        return generation == loadGeneration
    }
    
    // Helper to access items for collection view
    func item(at index: Int) -> FileItem? {
        guard let children = rootItem?.children,
              index >= 0, index < children.count else { return nil }
        return children[index]
    }
    
    var numberOfItems: Int {
        return rootItem?.children?.count ?? 0
    }
}
