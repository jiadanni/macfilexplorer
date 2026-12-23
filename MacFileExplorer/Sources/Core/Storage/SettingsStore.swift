import Foundation

/// Delegate for receiving notifications about settings changes.
///
/// Use this protocol to be notified when critical settings change without relying on NotificationCenter.
/// This allows for type-safe, testable communication with the settings store.
protocol SettingsStoreDelegate: AnyObject {
    /// Called when the preview pane visibility changes.
    ///
    /// - Parameters:
    ///   - settingsStore: The SettingsStore instance
    ///   - isVisible: Whether the preview pane is now visible
    func settingsStore(_ settingsStore: SettingsStoreProtocol, previewPaneVisibilityDidChange isVisible: Bool)
    
    /// Called when the hidden files visibility state changes.
    ///
    /// - Parameters:
    ///   - settingsStore: The SettingsStore instance
    ///   - isVisible: Whether hidden files are now visible
    func settingsStore(_ settingsStore: SettingsStoreProtocol, hiddenFilesStateDidChange isVisible: Bool)

    /// Called when the global folder color changes.
    func settingsStoreDidUpdateGlobalFolderColor(_ settingsStore: SettingsStoreProtocol)

    /// Called when the show file extensions setting changes.
    func settingsStore(_ settingsStore: SettingsStoreProtocol, showFileExtensionsDidChange show: Bool)

    /// Called when the easy select setting changes.
    func settingsStore(_ settingsStore: SettingsStoreProtocol, easySelectDidChange enabled: Bool)

    /// Called when the accent color changes.
    func settingsStoreDidUpdateAccentColor(_ settingsStore: SettingsStoreProtocol)

    /// Called when the terminal visibility changes.
    func settingsStore(_ settingsStore: SettingsStoreProtocol, terminalVisibilityDidChange isVisible: Bool)

    /// Called when icons must be redrawn (grayscale toggle). Defaults to the folder color callback,
    /// which already makes browsers reload their icons.
    func settingsStoreDidUpdateIconAppearance(_ settingsStore: SettingsStoreProtocol)

    /// Called once per write, or once per batch, with every key that was written or removed.
    /// Use it for settings that have no dedicated callback above.
    func settingsStore(_ settingsStore: SettingsStoreProtocol, didChangeValuesForKeys keys: Set<UserDefaults.Keys>)
}

/// Default implementations for SettingsStoreDelegate methods to make them optional
extension SettingsStoreDelegate {
    func settingsStore(_ settingsStore: SettingsStoreProtocol, previewPaneVisibilityDidChange isVisible: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, hiddenFilesStateDidChange isVisible: Bool) {}
    func settingsStoreDidUpdateGlobalFolderColor(_ settingsStore: SettingsStoreProtocol) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, showFileExtensionsDidChange show: Bool) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, easySelectDidChange enabled: Bool) {}
    func settingsStoreDidUpdateAccentColor(_ settingsStore: SettingsStoreProtocol) {}
    func settingsStore(_ settingsStore: SettingsStoreProtocol, terminalVisibilityDidChange isVisible: Bool) {}
    func settingsStoreDidUpdateIconAppearance(_ settingsStore: SettingsStoreProtocol) {
        settingsStoreDidUpdateGlobalFolderColor(settingsStore)
    }
    func settingsStore(_ settingsStore: SettingsStoreProtocol, didChangeValuesForKeys keys: Set<UserDefaults.Keys>) {}
}

/// Centralized type-safe access to application settings.
///
/// `SettingsStore` provides a single source of truth for all user preferences,
/// eliminating scattered `UserDefaults` access throughout the codebase.
///
/// **Benefits:**
/// - Type safety for all settings
/// - Testable through dependency injection
/// - Single place to document defaults
/// - Easier to track what settings exist
///
/// **Usage:**
/// ```swift
/// // Reading a setting
/// let showHidden = SettingsStore.shared.hiddenFilesState
///
/// // Writing a setting
/// SettingsStore.shared.hiddenFilesState = true
///
/// // Testing with custom UserDefaults
/// let testStore = SettingsStore(defaults: UserDefaults(suiteName: "test")!)
/// ```
///
/// **Thread Safety:** All properties are thread-safe as they use UserDefaults,
/// which is thread-safe for read/write operations.
final class SettingsStore: SettingsStoreProtocol {
    /// Shared singleton instance for app-wide access.
    static let shared = SettingsStore()

    private let defaults: UserDefaults
    private let delegates = NSHashTable<AnyObject>.weakObjects()

    /// Initialize with a specific UserDefaults instance.
    ///
    /// - Parameter defaults: The UserDefaults instance to use. Defaults to `.standard`.
    ///
    /// For production code, use the default parameter.
    /// For testing, inject a custom UserDefaults instance:
    /// ```swift
    /// let testDefaults = UserDefaults(suiteName: "test")!
    /// let testStore = SettingsStore(defaults: testDefaults)
    /// ```
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Delegates

    func addDelegate(_ delegate: SettingsStoreDelegate) {
        batchLock.withLock { delegates.add(delegate) }
    }

    func removeDelegate(_ delegate: SettingsStoreDelegate) {
        batchLock.withLock { delegates.remove(delegate) }
    }

    // MARK: - Change Dispatch

    private let batchLock = NSLock()
    /// Number of open `performBatchUpdates` calls, and the keys they have touched so far.
    private var batchDepth = 0
    private var batchedKeys: Set<UserDefaults.Keys> = []

    /// Coalesces the writes made in `updates`, so each callback and notification fires once at the end.
    func performBatchUpdates(_ updates: () throws -> Void) rethrows {
        batchLock.lock()
        batchDepth += 1
        batchLock.unlock()
        defer {
            batchLock.lock()
            batchDepth -= 1
            var finished: Set<UserDefaults.Keys> = []
            if batchDepth == 0 { swap(&finished, &batchedKeys) }
            batchLock.unlock()
            dispatchChanges(to: finished)
        }
        try updates()
    }

    private func recordChange(forKey rawKey: String) {
        guard let key = UserDefaults.Keys(rawValue: rawKey) else { return }
        batchLock.lock()
        let isBatching = batchDepth > 0
        if isBatching { batchedKeys.insert(key) }
        batchLock.unlock()
        if !isBatching { dispatchChanges(to: [key]) }
    }

    /// The only place that announces changes, so typed setters, `setValue`, Apply, import and
    /// reset all reach the same listeners exactly once.
    private func dispatchChanges(to keys: Set<UserDefaults.Keys>) {
        guard !keys.isEmpty else { return }
        var calls: [(SettingsStoreDelegate) -> Void] = []
        var notifications: [Notification.Name] = []

        if keys.contains(.showPreviewPane) {
            let value = previewPaneVisible
            calls.append { $0.settingsStore(self, previewPaneVisibilityDidChange: value) }
        }
        if keys.contains(.hiddenFilesState) {
            let value = hiddenFilesState
            calls.append { $0.settingsStore(self, hiddenFilesStateDidChange: value) }
        }
        if keys.contains(.terminalIsVisible) {
            let value = terminalIsVisible
            calls.append { $0.settingsStore(self, terminalVisibilityDidChange: value) }
        }
        if keys.contains(.showFileExtensions) {
            let value = showFileExtensions
            calls.append { $0.settingsStore(self, showFileExtensionsDidChange: value) }
        }
        if keys.contains(.enableEasySelect) {
            let value = enableEasySelect
            calls.append { $0.settingsStore(self, easySelectDidChange: value) }
        }
        if keys.contains(.globalFolderColor) || keys.contains(.globalFolderColors) {
            calls.append { $0.settingsStoreDidUpdateGlobalFolderColor(self) }
        }
        if keys.contains(.useGrayscaleIcons) {
            calls.append { $0.settingsStoreDidUpdateIconAppearance(self) }
        }
        if keys.contains(.accentColor) {
            calls.append { $0.settingsStoreDidUpdateAccentColor(self) }
            notifications.append(.accentColorDidChangeNotification)
        }
        if keys.contains(.useGrayscaleWindowControls) {
            notifications.append(.didChangeWindowControlAppearance)
        }
        if !keys.isDisjoint(with: Self.toolbarKeys) {
            notifications.append(.toolbarSettingsDidChangeNotification)
        }
        calls.append { $0.settingsStore(self, didChangeValuesForKeys: keys) }

        let currentDelegates = batchLock.withLock { delegates.allObjects.compactMap { $0 as? SettingsStoreDelegate } }
        let deliver = {
            for call in calls { currentDelegates.forEach(call) }
            for name in notifications { NotificationCenter.default.post(name: name, object: nil) }
        }
        if Thread.isMainThread {
            deliver()
        } else {
            Task { @MainActor in deliver() }
        }
    }

    private static let toolbarKeys: Set<UserDefaults.Keys> = [
        .showBackForwardButtons, .showViewModeButton, .showHiddenFilesButton, .showSplitButtons,
        .showPreviewPaneButton, .showNewFolderButton, .showSortButton,
        .showStorageAnalyzerButton, .showOpenTerminalButton
    ]

    /// Stored value, or the default declared once in `UserDefaults.Keys.defaultBoolValue`.
    private func bool(_ key: UserDefaults.Keys) -> Bool {
        guard let stored = defaults.object(forKey: key.rawValue) else { return key.defaultBoolValue }
        if let value = stored as? Bool { return value }
        // Launch arguments (`-key YES`) arrive as strings; UserDefaults knows how to read them.
        return stored is String ? defaults.bool(forKey: key.rawValue) : key.defaultBoolValue
    }

    // MARK: - General Settings
    
    /// Whether to show file extensions in file names.
    /// Default: `true`
    var showFileExtensions: Bool {
        get { bool(.showFileExtensions) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showFileExtensions.rawValue) }
    }

    /// Whether to display file icons in grayscale.
    /// Default: `false`
    var useGrayscaleIcons: Bool {
        get { bool(.useGrayscaleIcons) }
        set { setValue(newValue, forKey: UserDefaults.Keys.useGrayscaleIcons.rawValue) }
    }
    
    /// Whether to display window traffic lights in grayscale.
    /// Default: `false`
    var useGrayscaleWindowControls: Bool {
        get { bool(.useGrayscaleWindowControls) }
        set { setValue(newValue, forKey: UserDefaults.Keys.useGrayscaleWindowControls.rawValue) }
    }
    
    /// Current zoom level for the icon view.
    /// Default: `1.0`
    var zoomLevel: Double {
        get { defaults.object(forKey: UserDefaults.Keys.zoomLevel.rawValue) as? Double ?? 1.0 }
        set { setValue(newValue, forKey: UserDefaults.Keys.zoomLevel.rawValue) }
    }
    
    /// Whether to warn when changing file extensions.
    /// Default: `true`
    var warnOnExtensionChange: Bool {
        get { bool(.warnOnExtensionChange) }
        set { setValue(newValue, forKey: UserDefaults.Keys.warnOnExtensionChange.rawValue) }
    }
    
    /// Whether to enable easy select mode (single-click selection).
    /// Default: `false`
    var enableEasySelect: Bool {
        get { bool(.enableEasySelect) }
        set { setValue(newValue, forKey: UserDefaults.Keys.enableEasySelect.rawValue) }
    }
    
    /// Startup folder path. If nil, uses default behavior.
    /// Default: `nil`
    var startupFolder: String? {
        get { defaults.string(forKey: UserDefaults.Keys.startupFolder.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.startupFolder.rawValue) }
    }

    /// Accent color for UI elements.
    /// Key: UserDefaults.Keys.accentColor
    var accentColor: Data? {
        get { defaults.data(forKey: UserDefaults.Keys.accentColor.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.accentColor.rawValue) }
    }

    // MARK: - Preview Pane Settings
    
    /// Whether the preview pane is visible.
    /// Default: `false`
    var previewPaneVisible: Bool {
        get { bool(.showPreviewPane) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showPreviewPane.rawValue) }
    }
    
    /// Preview pane position: "right" or "bottom".
    /// Default: `"right"`
    var previewPanePosition: String {
        get { defaults.string(forKey: UserDefaults.Keys.previewPanePosition.rawValue) ?? "right" }
        set { setValue(newValue, forKey: UserDefaults.Keys.previewPanePosition.rawValue) }
    }
    
    /// Preview pane width in points.
    /// Default: `300.0`
    var previewPaneWidth: CGFloat {
        get { 
            let value = defaults.double(forKey: UserDefaults.Keys.previewPaneWidth.rawValue)
            return value > 0 ? CGFloat(value) : 300.0
        }
        set { setValue(Double(newValue), forKey: UserDefaults.Keys.previewPaneWidth.rawValue) }
    }

    // MARK: - View Settings
    
    /// Default view mode for new file browser instances.
    /// Default: `.list`
    var defaultViewMode: ViewMode {
        get {
            if let raw = defaults.string(forKey: UserDefaults.Keys.defaultViewMode.rawValue),
               let mode = Self.viewMode(fromStored: raw) {
                return mode
            }
            return .list
        }
        set { setValue(newValue.rawValue, forKey: UserDefaults.Keys.defaultViewMode.rawValue) }
    }
    
    /// Parses a stored view mode: the raw value, or the lowercase names Preferences writes.
    static func viewMode(fromStored raw: String) -> ViewMode? {
        if let mode = ViewMode(rawValue: raw) { return mode }
        switch raw.lowercased() {
        case "list": return .list
        case "icons": return .icons
        case "columns": return .columns
        case "windowslist": return .windowsList
        default: return nil
        }
    }

    /// Default sort column.
    /// Default: `"NameColumn"`
    var defaultSortColumn: String {
        get { defaults.string(forKey: UserDefaults.Keys.defaultSortColumn.rawValue) ?? AppConfig.ColumnID.name }
        set { setValue(newValue, forKey: UserDefaults.Keys.defaultSortColumn.rawValue) }
    }
    
    /// Default sort direction.
    /// Default: `true` (ascending)
    var defaultSortAscending: Bool {
        get { bool(.defaultSortAscending) }
        set { setValue(newValue, forKey: UserDefaults.Keys.defaultSortAscending.rawValue) }
    }
    
    /// Whether to calculate and show folder sizes.
    /// Default: `false` (performance consideration)
    var showFolderSizes: Bool {
        get { bool(.showFolderSizes) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showFolderSizes.rawValue) }
    }

    // MARK: - Tabs Settings
    
    /// Whether to restore tabs when reopening the app.
    /// Default: `false`
    var restoreTabsOnReopen: Bool {
        get { bool(.restoreTabsOnReopen) }
        set { setValue(newValue, forKey: UserDefaults.Keys.restoreTabsOnReopen.rawValue) }
    }

    // MARK: - Sidebar Settings
    
    /// Whether to show Favorites section in sidebar.
    /// Default: `true`
    var showFavorites: Bool {
        get { bool(.showFavorites) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showFavorites.rawValue) }
    }
    
    /// Whether to show Recents section in sidebar.
    /// Default: `true`
    var showRecents: Bool {
        get { bool(.showRecents) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showRecents.rawValue) }
    }
    
    /// Whether to show Locations section in sidebar.
    /// Default: `true`
    var showLocations: Bool {
        get { bool(.showLocations) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showLocations.rawValue) }
    }
    
    /// Sidebar section order index.
    /// Default: `0`
    var sidebarOrder: Int {
        get { defaults.integer(forKey: UserDefaults.Keys.sidebarOrder.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.sidebarOrder.rawValue) }
    }
    
    /// Whether to expand sidebar to current directory.
    /// Default: `false`
    var expandSidebarToCurrentDirectory: Bool {
        get { bool(.expandSidebarToCurrentDirectory) }
        set { setValue(newValue, forKey: UserDefaults.Keys.expandSidebarToCurrentDirectory.rawValue) }
    }

    // MARK: - Terminal Settings

    /// Whether to open terminal by default.
    /// Default: `false`
    var openTerminalByDefault: Bool {
        get { bool(.openTerminalByDefault) }
        set { setValue(newValue, forKey: UserDefaults.Keys.openTerminalByDefault.rawValue) }
    }

    // MARK: - Status Bar Settings
    
    /// Whether to show the status bar.
    /// Default: `true`
    var showStatusBar: Bool {
        get { bool(.showStatusBar) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showStatusBar.rawValue) }
    }

    // MARK: - File Operations Settings
    
    /// Whether to auto-rename files on conflict.
    /// Default: `false`
    var autoRenameOnConflict: Bool {
        get { bool(.autoRenameOnConflict) }
        set { setValue(newValue, forKey: UserDefaults.Keys.autoRenameOnConflict.rawValue) }
    }
    
    /// Whether delete only works with backspace key.
    /// Default: `false`
    var deleteWithBackspaceOnly: Bool {
        get { bool(.deleteWithBackspaceOnly) }
        set { setValue(newValue, forKey: UserDefaults.Keys.deleteWithBackspaceOnly.rawValue) }
    }
    
    /// Whether to confirm copy operations.
    /// Default: `true`
    var confirmCopyOperations: Bool {
        get { bool(.confirmCopyOperations) }
        set { setValue(newValue, forKey: UserDefaults.Keys.confirmCopyOperations.rawValue) }
    }
    
    /// Whether to confirm move operations.
    /// Default: `true`
    var confirmMoveOperations: Bool {
        get { bool(.confirmMoveOperations) }
        set { setValue(newValue, forKey: UserDefaults.Keys.confirmMoveOperations.rawValue) }
    }
    
    /// Whether to confirm delete operations.
    /// Default: `true`
    var confirmDeleteOperations: Bool {
        get { bool(.confirmDeleteOperations) }
        set { setValue(newValue, forKey: UserDefaults.Keys.confirmDeleteOperations.rawValue) }
    }
    
    /// Whether to show operation progress dialogs.
    /// Default: `true`
    var showOperationProgress: Bool {
        get { bool(.showOperationProgress) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showOperationProgress.rawValue) }
    }

    // MARK: - Filter Settings

    /// Persisted filter criteria data.
    /// Key: AppConfig.SettingsKeys.filterCriteria
    var filterCriteriaData: Data? {
        get { defaults.data(forKey: AppConfig.SettingsKeys.filterCriteria) }
        set { defaults.set(newValue, forKey: AppConfig.SettingsKeys.filterCriteria) }
    }

    /// Search history entries.
    /// Key: AppConfig.SettingsKeys.searchHistory
    var searchHistory: [String] {
        get { defaults.array(forKey: AppConfig.SettingsKeys.searchHistory) as? [String] ?? [] }
        set { defaults.set(newValue, forKey: AppConfig.SettingsKeys.searchHistory) }
    }

    // MARK: - Toolbar Settings
    
    /// Whether to show back/forward buttons in toolbar.
    /// Default: `true`
    var showBackForwardButtons: Bool {
        get { bool(.showBackForwardButtons) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showBackForwardButtons.rawValue) }
    }
    
    /// Whether to show view mode button in toolbar.
    /// Default: `true`
    var showViewModeButton: Bool {
        get { bool(.showViewModeButton) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showViewModeButton.rawValue) }
    }
    
    /// Whether to show hidden files button in toolbar.
    /// Default: `true`
    var showHiddenFilesButton: Bool {
        get { bool(.showHiddenFilesButton) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showHiddenFilesButton.rawValue) }
    }
    
    /// Whether to show split buttons in toolbar.
    /// Default: `true`
    var showSplitButtons: Bool {
        get { bool(.showSplitButtons) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showSplitButtons.rawValue) }
    }
    
    /// Whether to show preview pane button in toolbar.
    /// Default: `true`
    var showPreviewPaneButton: Bool {
        get { bool(.showPreviewPaneButton) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showPreviewPaneButton.rawValue) }
    }
    
    /// Whether to show new folder button in toolbar.
    /// Default: `true`
    var showNewFolderButton: Bool {
        get { bool(.showNewFolderButton) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showNewFolderButton.rawValue) }
    }
    
    /// Whether to show sort button in toolbar.
    /// Default: `true`
    var showSortButton: Bool {
        get { bool(.showSortButton) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showSortButton.rawValue) }
    }
    
    /// Whether to show storage analyzer button in toolbar.
    /// Default: `true`
    var showStorageAnalyzerButton: Bool {
        get { bool(.showStorageAnalyzerButton) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showStorageAnalyzerButton.rawValue) }
    }
    
    /// Whether to show open terminal button in toolbar.
    /// Default: `true`
    var showOpenTerminalButton: Bool {
        get { bool(.showOpenTerminalButton) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showOpenTerminalButton.rawValue) }
    }

    // MARK: - Start Page Settings
    
    /// Whether app has been launched before.
    /// Default: `false`
    var hasLaunchedBefore: Bool {
        get { bool(.hasLaunchedBefore) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hasLaunchedBefore.rawValue) }
    }
    
    /// Whether to show start page on launch.
    /// Default: `false`
    var showStartOnLaunch: Bool {
        get { bool(.showStartOnLaunch) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showStartOnLaunch.rawValue) }
    }

    /// Whether onboarding is complete.
    /// Default: `false`
    var hasCompletedOnboarding: Bool {
        get { bool(.hasCompletedOnboarding) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hasCompletedOnboarding.rawValue) }
    }

    /// Whether the welcome widget was dismissed.
    /// Default: `false`
    var dismissedWelcome: Bool {
        get { bool(.dismissedWelcome) }
        set { setValue(newValue, forKey: UserDefaults.Keys.dismissedWelcome.rawValue) }
    }

    // MARK: - Split Panes Settings
    
    /// Maximum number of split panes.
    /// Default: `2`, Maximum: `8`
    var maximumPanes: Int {
        get {
            let value = defaults.integer(forKey: UserDefaults.Keys.maximumPanes.rawValue)
            return value > 0 ? min(value, 8) : 2
        }
        set { setValue(min(max(newValue, 1), 8), forKey: UserDefaults.Keys.maximumPanes.rawValue) }
    }

    // MARK: - Go Menu Settings

    /// Whether to show Home in the Go menu.
    /// Default: `true`
    var showGoHome: Bool {
        get { bool(.showGoHome) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoHome.rawValue) }
    }

    /// Whether to show Desktop in the Go menu.
    /// Default: `false`
    var showGoDesktop: Bool {
        get { bool(.showGoDesktop) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoDesktop.rawValue) }
    }

    /// Whether to show Documents in the Go menu.
    /// Default: `false`
    var showGoDocuments: Bool {
        get { bool(.showGoDocuments) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoDocuments.rawValue) }
    }

    /// Whether to show Downloads in the Go menu.
    /// Default: `true`
    var showGoDownloads: Bool {
        get { bool(.showGoDownloads) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoDownloads.rawValue) }
    }

    /// Whether to show Applications in the Go menu.
    /// Default: `false`
    var showGoApplications: Bool {
        get { bool(.showGoApplications) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoApplications.rawValue) }
    }

    /// Whether to show Utilities in the Go menu.
    /// Default: `false`
    var showGoUtilities: Bool {
        get { bool(.showGoUtilities) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoUtilities.rawValue) }
    }

    /// Whether to show Library in the Go menu.
    /// Default: `false`
    var showGoLibrary: Bool {
        get { bool(.showGoLibrary) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoLibrary.rawValue) }
    }

    /// Whether to show Computer in the Go menu.
    /// Default: `false`
    var showGoComputer: Bool {
        get { bool(.showGoComputer) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoComputer.rawValue) }
    }

    /// Whether to show AirDrop in the Go menu.
    /// Default: `false`
    var showGoAirDrop: Bool {
        get { bool(.showGoAirDrop) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoAirDrop.rawValue) }
    }

    /// Whether to show Network in the Go menu.
    /// Default: `false`
    var showGoNetwork: Bool {
        get { bool(.showGoNetwork) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoNetwork.rawValue) }
    }

    /// Whether to show iCloud Drive in the Go menu.
    /// Default: `false`
    var showGoiCloudDrive: Bool {
        get { bool(.showGoiCloudDrive) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoiCloudDrive.rawValue) }
    }

    /// Whether to show Recent Items in the Go menu.
    /// Default: `false`
    var showGoRecent: Bool {
        get { bool(.showGoRecent) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoRecent.rawValue) }
    }

    /// Whether to show Connect to Server in the Go menu.
    /// Default: `false`
    var showGoConnectToServer: Bool {
        get { bool(.showGoConnectToServer) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showGoConnectToServer.rawValue) }
    }

    // MARK: - Window Layout Settings

    /// Fixed sidebar width in points.
    /// Default: `0` (use UI fallback)
    var sidebarFixedWidth: Double {
        get { defaults.double(forKey: UserDefaults.Keys.sidebarFixedWidth.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.sidebarFixedWidth.rawValue) }
    }

    /// Whether the terminal panel was visible.
    /// Default: `false`
    var terminalIsVisible: Bool {
        get { bool(.terminalIsVisible) }
        set { setValue(newValue, forKey: UserDefaults.Keys.terminalIsVisible.rawValue) }
    }

    // MARK: - Favorites Widget Settings

    /// Saved favorite folders for the Start page widget.
    var favoriteWidgetFolders: [String] {
        get { defaults.array(forKey: UserDefaults.Keys.favoriteWidgetFolders.rawValue) as? [String] ?? [] }
        set { setValue(newValue, forKey: UserDefaults.Keys.favoriteWidgetFolders.rawValue) }
    }

    // MARK: - Storage Analyzer Settings

    /// Last scan path for the Storage Analyzer.
    var storageAnalyzerLastScanPath: String? {
        get { defaults.string(forKey: UserDefaults.Keys.storageAnalyzerLastScanPath.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.storageAnalyzerLastScanPath.rawValue) }
    }

    // MARK: - Context Menu Settings
    
    /// Whether to show keyboard shortcuts in context menus.
    /// Default: `true`
    var showContextMenuHotkeys: Bool {
        get { bool(.showContextMenuHotkeys) }
        set { setValue(newValue, forKey: UserDefaults.Keys.showContextMenuHotkeys.rawValue) }
    }
    
    /// Whether to hide "Open With" in context menu.
    /// Default: `false`
    var hideOpenWith: Bool {
        get { bool(.hideOpenWith) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideOpenWith.rawValue) }
    }
    
    /// Whether to hide "Get Info" in context menu.
    /// Default: `false`
    var hideGetInfo: Bool {
        get { bool(.hideGetInfo) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideGetInfo.rawValue) }
    }
    
    /// Whether to hide "Copy" in context menu.
    /// Default: `false`
    var hideCopy: Bool {
        get { bool(.hideCopy) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideCopy.rawValue) }
    }
    
    /// Whether to hide "Cut" in context menu.
    /// Default: `false`
    var hideCut: Bool {
        get { bool(.hideCut) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideCut.rawValue) }
    }
    
    /// Whether to hide "Paste" in context menu.
    /// Default: `false`
    var hidePaste: Bool {
        get { bool(.hidePaste) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hidePaste.rawValue) }
    }
    
    /// Whether to hide "Rename" in context menu.
    /// Default: `false`
    var hideRename: Bool {
        get { bool(.hideRename) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideRename.rawValue) }
    }
    
    /// Whether to hide "Move to Trash" in context menu.
    /// Default: `false`
    var hideMoveToTrash: Bool {
        get { bool(.hideMoveToTrash) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideMoveToTrash.rawValue) }
    }
    
    /// Whether to hide "New Folder" in context menu.
    /// Default: `false`
    var hideNewFolder: Bool {
        get { bool(.hideNewFolder) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideNewFolder.rawValue) }
    }
    
    /// Whether to hide "Show in Finder" in context menu.
    /// Default: `false`
    var hideShowInFinder: Bool {
        get { bool(.hideShowInFinder) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hideShowInFinder.rawValue) }
    }
    
    // MARK: - Column Visibility
    
    /// Dictionary storing column visibility preferences.
    /// Key: Column identifier, Value: Visibility
    var columnVisibility: [String: Bool] {
        get { defaults.dictionary(forKey: UserDefaults.Keys.columnVisibility.rawValue) as? [String: Bool] ?? [:] }
        set { setValue(newValue, forKey: UserDefaults.Keys.columnVisibility.rawValue) }
    }
    
    // MARK: - Hidden Files State
    
    /// Current hidden files visibility state.
    /// Default: `false`
    var hiddenFilesState: Bool {
        get { bool(.hiddenFilesState) }
        set { setValue(newValue, forKey: UserDefaults.Keys.hiddenFilesState.rawValue) }
    }

    // MARK: - Settings Placement
    
    /// Whether to open settings in a tab instead of a window.
    /// Default: `true`
    var openSettingsInTab: Bool {
        get { bool(.openSettingsInTab) }
        set { setValue(newValue, forKey: UserDefaults.Keys.openSettingsInTab.rawValue) }
    }

    // MARK: - Data Source Settings

    /// Dictionary storing per-folder sort preferences.
    /// Key: Folder path, Value: "ColumnName|asc/desc"
    internal var folderSortPreferences: [String: String] {
        get { defaults.dictionary(forKey: UserDefaults.Keys.folderSortPreferences.rawValue) as? [String: String] ?? [:] }
        set { setValue(newValue, forKey: UserDefaults.Keys.folderSortPreferences.rawValue) }
    }

    // MARK: - Sidebar Favorites
    
    /// List of paths favorited in the sidebar.
    /// Default: `[]` (will be populated by SidebarViewController logic if empty)
    /// Key: "SidebarFavorites"
    var sidebarFavorites: [String] {
        get { defaults.array(forKey: UserDefaults.Keys.sidebarFavorites.rawValue) as? [String] ?? [] }
        set { setValue(newValue, forKey: UserDefaults.Keys.sidebarFavorites.rawValue) }
    }
    
    // MARK: - Permissions Management
    
    /// Flag indicating if permissions migration has occurred.
    /// Key: "hasMigratedPermissions"
    var permissionsMigrationFlag: Bool {
        get { defaults.bool(forKey: "hasMigratedPermissions") }
        set { defaults.set(newValue, forKey: "hasMigratedPermissions") }
    }
    
    /// Array of paths that have been granted access.
    /// Key: "grantedDirectories"
    var grantedDirectories: [String] {
        get { defaults.array(forKey: "grantedDirectories") as? [String] ?? [] }
        set { defaults.set(newValue, forKey: "grantedDirectories") }
    }
    
    /// Array of security-scoped bookmarks for granted directories.
    /// Key: "grantedDirectoryBookmarks"
    var grantedDirectoryBookmarks: [Data] {
        get {
            if let data = KeychainStore.loadData(forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey),
               let decoded = try? JSONDecoder().decode([Data].self, from: data) {
                return decoded
            }

            // Keychain empty or unavailable: fall back to the UserDefaults copy, and only
            // migrate it (dropping the original) once the keychain write has succeeded.
            let legacy = defaults.array(forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey) as? [Data] ?? []
            if !legacy.isEmpty,
               let encoded = try? JSONEncoder().encode(legacy),
               KeychainStore.saveData(encoded, forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey) {
                defaults.removeObject(forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey)
            }
            return legacy
        }
        set {
            if newValue.isEmpty {
                KeychainStore.deleteData(forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey)
                defaults.removeObject(forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey)
                return
            }

            if let encoded = try? JSONEncoder().encode(newValue),
               KeychainStore.saveData(encoded, forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey) {
                defaults.removeObject(forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey)
            } else {
                // Keychain refused the write (locked, denied, signature change): keep the
                // bookmarks in UserDefaults rather than losing the user's folder grants.
                defaults.set(newValue, forKey: AppConfig.Keychain.grantedDirectoryBookmarksKey)
            }
        }
    }
    
    /// Helper to get the last time a contextual permission was asked for a specific key.
    func lastContextualPermissionDate(for key: String) -> Date? {
        return defaults.object(forKey: key) as? Date
    }
    
    /// Helper to set the last time a contextual permission was asked.
    func setLastContextualPermissionDate(_ date: Date, for key: String) {
        defaults.set(date, forKey: key)
    }
    
    // MARK: - Color Manager Settings
    
    /// Global folder color applied to all folders (unless overridden).
    /// Key: UserDefaults.Keys.globalFolderColor
    var globalFolderColor: Data? {
        get { defaults.data(forKey: UserDefaults.Keys.globalFolderColor.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.globalFolderColor.rawValue) }
    }

    /// Legacy support for global folder color stored as Hex string.
    /// Key: UserDefaults.Keys.globalFolderColor
    var globalFolderColorHex: String? {
        get { defaults.string(forKey: UserDefaults.Keys.globalFolderColor.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.globalFolderColor.rawValue) }
    }
    
    /// Custom folder colors.
    /// Key: "GlobalFolderColors"
    var folderColors: [String: String] {
        get { defaults.dictionary(forKey: UserDefaults.Keys.globalFolderColors.rawValue) as? [String: String] ?? [:] }
        set { setValue(newValue, forKey: UserDefaults.Keys.globalFolderColors.rawValue) }
    }

    // MARK: - View Options Settings

    func loadViewOptions() -> ViewOptions {
        defaults.loadViewOptions()
    }

    func saveViewOptions(_ options: ViewOptions) {
        defaults.saveViewOptions(options)
    }

    // MARK: - Operation Metrics

    var operationMetricsLogData: Data? {
        get { defaults.data(forKey: UserDefaults.Keys.operationMetricsLog.rawValue) }
        set { setValue(newValue, forKey: UserDefaults.Keys.operationMetricsLog.rawValue) }
    }

    // MARK: - Utility Methods
    
    /// Resets all settings to their default values.
    ///
    /// **Warning:** This operation cannot be undone.
    func resetToDefaults() {
        performBatchUpdates {
            for key in UserDefaults.Keys.allCases where defaults.object(forKey: key.rawValue) != nil {
                removeValue(forKey: key.rawValue)
            }
        }
        // Filter state is stored under ad-hoc keys rather than `UserDefaults.Keys`.
        defaults.removeObject(forKey: AppConfig.SettingsKeys.filterCriteria)
        defaults.removeObject(forKey: AppConfig.SettingsKeys.searchHistory)
    }

    // MARK: - Compatibility Helpers

    func data(forKey key: String) -> Data? {
        defaults.data(forKey: key)
    }

    func value(forKey key: String) -> Any? {
        defaults.object(forKey: key)
    }

    /// Writes a raw value and announces it like the matching typed setter would.
    func setValue(_ value: Any?, forKey key: String) {
        defaults.set(value, forKey: key)
        recordChange(forKey: key)
    }

    func removeValue(forKey key: String) {
        defaults.removeObject(forKey: key)
        recordChange(forKey: key)
    }
}
