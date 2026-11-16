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
    private enum AdditionalKeys {
        static let sidebarFixedWidth = UserDefaults.Keys.sidebarFixedWidth.rawValue
        static let terminalIsVisible = UserDefaults.Keys.terminalIsVisible.rawValue
        static let favoriteWidgetFolders = UserDefaults.Keys.favoriteWidgetFolders.rawValue
        static let storageAnalyzerLastScanPath = UserDefaults.Keys.storageAnalyzerLastScanPath.rawValue
        static let operationMetricsLog = UserDefaults.Keys.operationMetricsLog.rawValue
    }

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
        delegates.add(delegate)
    }

    func removeDelegate(_ delegate: SettingsStoreDelegate) {
        delegates.remove(delegate)
    }

    private func notifyDelegates(_ block: @escaping (SettingsStoreDelegate) -> Void) {
        let currentDelegates = delegates.allObjects.compactMap { $0 as? SettingsStoreDelegate }
        let notifyBlock = {
            currentDelegates.forEach { block($0) }
        }
        if Thread.isMainThread {
            notifyBlock()
        } else {
            Task { @MainActor in
                notifyBlock()
            }
        }
    }

    // MARK: - Grouped Settings Access
    /// Access to organized setting groups for better code clarity.
    /// See SettingsStoreGroups.swift for available groups.
    
    var appearance: AppearanceSettings {
        AppearanceSettings(store: self)
    }
    
    var view: ViewSettings {
        ViewSettings(store: self)
    }
    
    var fileOperations: FileOperationsSettings {
        FileOperationsSettings(store: self)
    }
    
    var uiVisibility: UIVisibilitySettings {
        UIVisibilitySettings(store: self)
    }
    
    var contextMenu: ContextMenuSettings {
        ContextMenuSettings(store: self)
    }
    
    var sidebar: SidebarSettings {
        SidebarSettings(store: self)
    }
    
    var goMenu: GoMenuSettings {
        GoMenuSettings(store: self)
    }
    
    var startPage: StartPageSettings {
        StartPageSettings(store: self)
    }
    
    var windowLayout: WindowLayoutSettings {
        WindowLayoutSettings(store: self)
    }
    
    var terminal: TerminalSettings {
        TerminalSettings(store: self)
    }
    
    var other: OtherSettings {
        OtherSettings(store: self)
    }

    // MARK: - General Settings
    
    /// Whether to show file extensions in file names.
    /// Default: `true`
    var showFileExtensions: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showFileExtensions.rawValue) as? Bool ?? true }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.showFileExtensions.rawValue)
            notifyDelegates { $0.settingsStore(self, showFileExtensionsDidChange: newValue) }
        }
    }

    /// Whether to display file icons in grayscale.
    /// Default: `false`
    var useGrayscaleIcons: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.useGrayscaleIcons.rawValue) }
        set {
            defaults.set(newValue, forKey: UserDefaults.Keys.useGrayscaleIcons.rawValue)
        }
    }
    
    /// Whether to display window traffic lights in grayscale.
    /// Default: `false`
    var useGrayscaleWindowControls: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.useGrayscaleWindowControls.rawValue) }
        set {
            defaults.set(newValue, forKey: UserDefaults.Keys.useGrayscaleWindowControls.rawValue)
        }
    }
    
    /// Current zoom level for the icon view.
    /// Default: `1.0`
    var zoomLevel: Double {
        get { defaults.object(forKey: UserDefaults.Keys.zoomLevel.rawValue) as? Double ?? 1.0 }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.zoomLevel.rawValue)
            notifyDelegates { _ in } // No specific delegate method yet
        }
    }
    
    /// Whether to warn when changing file extensions.
    /// Default: `true`
    var warnOnExtensionChange: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.warnOnExtensionChange.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.warnOnExtensionChange.rawValue) }
    }
    
    /// Whether to enable easy select mode (single-click selection).
    /// Default: `false`
    var enableEasySelect: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.enableEasySelect.rawValue) }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.enableEasySelect.rawValue)
             notifyDelegates { $0.settingsStore(self, easySelectDidChange: newValue) }
        }
    }
    
    /// Startup folder path. If nil, uses default behavior.
    /// Default: `nil`
    var startupFolder: String? {
        get { defaults.string(forKey: UserDefaults.Keys.startupFolder.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.startupFolder.rawValue) }
    }

    /// Accent color for UI elements.
    /// Key: UserDefaults.Keys.accentColor
    var accentColor: Data? {
        get { defaults.data(forKey: UserDefaults.Keys.accentColor.rawValue) }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.accentColor.rawValue)
            notifyDelegates { $0.settingsStoreDidUpdateAccentColor(self) }
        }
    }

    // MARK: - Preview Pane Settings
    
    /// Whether the preview pane is visible.
    /// Default: `false`
    var previewPaneVisible: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showPreviewPane.rawValue) }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.showPreviewPane.rawValue)
            notifyDelegates { delegate in
                delegate.settingsStore(self, previewPaneVisibilityDidChange: newValue)
            }
        }
    }
    
    /// Preview pane position: "right" or "bottom".
    /// Default: `"right"`
    var previewPanePosition: String {
        get { defaults.string(forKey: UserDefaults.Keys.previewPanePosition.rawValue) ?? "right" }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.previewPanePosition.rawValue) }
    }
    
    /// Preview pane width in points.
    /// Default: `300.0`
    var previewPaneWidth: CGFloat {
        get { 
            let value = defaults.double(forKey: UserDefaults.Keys.previewPaneWidth.rawValue)
            return value > 0 ? CGFloat(value) : 300.0
        }
        set { defaults.set(Double(newValue), forKey: UserDefaults.Keys.previewPaneWidth.rawValue) }
    }

    // MARK: - View Settings
    
    /// Default view mode for new file browser instances.
    /// Default: `.list`
    var defaultViewMode: ViewMode {
        get {
            if let raw = defaults.string(forKey: UserDefaults.Keys.defaultViewMode.rawValue) {
                if let mode = ViewMode(rawValue: raw) {
                    return mode
                }
                switch raw.lowercased() {
                case "list":
                    return .list
                case "icons":
                    return .icons
                case "columns":
                    return .columns
                case "windowslist":
                    return .windowsList
                default:
                    break
                }
            }
            return .list
        }
        set { defaults.set(newValue.rawValue, forKey: UserDefaults.Keys.defaultViewMode.rawValue) }
    }
    
    /// Default sort column.
    /// Default: `"NameColumn"`
    var defaultSortColumn: String {
        get { defaults.string(forKey: UserDefaults.Keys.defaultSortColumn.rawValue) ?? AppConfig.ColumnID.name }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.defaultSortColumn.rawValue) }
    }
    
    /// Default sort direction.
    /// Default: `true` (ascending)
    var defaultSortAscending: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.defaultSortAscending.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.defaultSortAscending.rawValue) }
    }
    
    /// Whether to calculate and show folder sizes.
    /// Default: `false` (performance consideration)
    var showFolderSizes: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showFolderSizes.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showFolderSizes.rawValue) }
    }

    // MARK: - Tabs Settings
    
    /// Whether to restore tabs when reopening the app.
    /// Default: `false`
    var restoreTabsOnReopen: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.restoreTabsOnReopen.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.restoreTabsOnReopen.rawValue) }
    }

    // MARK: - Sidebar Settings
    
    /// Whether to show Favorites section in sidebar.
    /// Default: `true`
    var showFavorites: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showFavorites.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showFavorites.rawValue) }
    }
    
    /// Whether to show Recents section in sidebar.
    /// Default: `true`
    var showRecents: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showRecents.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showRecents.rawValue) }
    }
    
    /// Whether to show Locations section in sidebar.
    /// Default: `true`
    var showLocations: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showLocations.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showLocations.rawValue) }
    }
    
    /// Sidebar section order index.
    /// Default: `0`
    var sidebarOrder: Int {
        get { defaults.integer(forKey: UserDefaults.Keys.sidebarOrder.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.sidebarOrder.rawValue) }
    }
    
    /// Whether to expand sidebar to current directory.
    /// Default: `false`
    var expandSidebarToCurrentDirectory: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.expandSidebarToCurrentDirectory.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.expandSidebarToCurrentDirectory.rawValue) }
    }

    // MARK: - Terminal Settings

    /// Whether to open terminal by default.
    /// Default: `false`
    var openTerminalByDefault: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.openTerminalByDefault.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.openTerminalByDefault.rawValue) }
    }

    // MARK: - Status Bar Settings
    
    /// Whether to show the status bar.
    /// Default: `true`
    var showStatusBar: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showStatusBar.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showStatusBar.rawValue) }
    }

    // MARK: - File Operations Settings
    
    /// Whether to auto-rename files on conflict.
    /// Default: `false`
    var autoRenameOnConflict: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.autoRenameOnConflict.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.autoRenameOnConflict.rawValue) }
    }
    
    /// Whether delete only works with backspace key.
    /// Default: `false`
    var deleteWithBackspaceOnly: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.deleteWithBackspaceOnly.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.deleteWithBackspaceOnly.rawValue) }
    }
    
    /// Whether to confirm copy operations.
    /// Default: `true`
    var confirmCopyOperations: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.confirmCopyOperations.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.confirmCopyOperations.rawValue) }
    }
    
    /// Whether to confirm move operations.
    /// Default: `true`
    var confirmMoveOperations: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.confirmMoveOperations.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.confirmMoveOperations.rawValue) }
    }
    
    /// Whether to confirm delete operations.
    /// Default: `true`
    var confirmDeleteOperations: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.confirmDeleteOperations.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.confirmDeleteOperations.rawValue) }
    }
    
    /// Whether to show operation progress dialogs.
    /// Default: `true`
    var showOperationProgress: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showOperationProgress.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showOperationProgress.rawValue) }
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
        get { defaults.object(forKey: UserDefaults.Keys.showBackForwardButtons.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showBackForwardButtons.rawValue) }
    }
    
    /// Whether to show view mode button in toolbar.
    /// Default: `true`
    var showViewModeButton: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showViewModeButton.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showViewModeButton.rawValue) }
    }
    
    /// Whether to show hidden files button in toolbar.
    /// Default: `true`
    var showHiddenFilesButton: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showHiddenFilesButton.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showHiddenFilesButton.rawValue) }
    }
    
    /// Whether to show split buttons in toolbar.
    /// Default: `true`
    var showSplitButtons: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showSplitButtons.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showSplitButtons.rawValue) }
    }
    
    /// Whether to show preview pane button in toolbar.
    /// Default: `true`
    var showPreviewPaneButton: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showPreviewPaneButton.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showPreviewPaneButton.rawValue) }
    }
    
    /// Whether to show new folder button in toolbar.
    /// Default: `true`
    var showNewFolderButton: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showNewFolderButton.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showNewFolderButton.rawValue) }
    }
    
    /// Whether to show sort button in toolbar.
    /// Default: `true`
    var showSortButton: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showSortButton.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showSortButton.rawValue) }
    }
    
    /// Whether to show storage analyzer button in toolbar.
    /// Default: `true`
    var showStorageAnalyzerButton: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showStorageAnalyzerButton.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showStorageAnalyzerButton.rawValue) }
    }
    
    /// Whether to show open terminal button in toolbar.
    /// Default: `true`
    var showOpenTerminalButton: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showOpenTerminalButton.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showOpenTerminalButton.rawValue) }
    }

    // MARK: - Start Page Settings
    
    /// Whether app has been launched before.
    /// Default: `false`
    var hasLaunchedBefore: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hasLaunchedBefore.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hasLaunchedBefore.rawValue) }
    }
    
    /// Whether to show start page on launch.
    /// Default: `false`
    var showStartOnLaunch: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showStartOnLaunch.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showStartOnLaunch.rawValue) }
    }

    /// Whether onboarding is complete.
    /// Default: `false`
    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hasCompletedOnboarding.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hasCompletedOnboarding.rawValue) }
    }

    /// Whether the welcome widget was dismissed.
    /// Default: `false`
    var dismissedWelcome: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.dismissedWelcome.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.dismissedWelcome.rawValue) }
    }

    // MARK: - Split Panes Settings
    
    /// Maximum number of split panes.
    /// Default: `2`, Maximum: `8`
    var maximumPanes: Int {
        get {
            let value = defaults.integer(forKey: UserDefaults.Keys.maximumPanes.rawValue)
            return value > 0 ? min(value, 8) : 2
        }
        set { defaults.set(min(max(newValue, 1), 8), forKey: UserDefaults.Keys.maximumPanes.rawValue) }
    }

    // MARK: - Go Menu Settings

    /// Whether to show Home in the Go menu.
    /// Default: `true`
    var showGoHome: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showGoHome.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoHome.rawValue) }
    }

    /// Whether to show Desktop in the Go menu.
    /// Default: `false`
    var showGoDesktop: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoDesktop.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoDesktop.rawValue) }
    }

    /// Whether to show Documents in the Go menu.
    /// Default: `false`
    var showGoDocuments: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoDocuments.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoDocuments.rawValue) }
    }

    /// Whether to show Downloads in the Go menu.
    /// Default: `true`
    var showGoDownloads: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showGoDownloads.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoDownloads.rawValue) }
    }

    /// Whether to show Applications in the Go menu.
    /// Default: `false`
    var showGoApplications: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoApplications.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoApplications.rawValue) }
    }

    /// Whether to show Utilities in the Go menu.
    /// Default: `false`
    var showGoUtilities: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoUtilities.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoUtilities.rawValue) }
    }

    /// Whether to show Library in the Go menu.
    /// Default: `false`
    var showGoLibrary: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoLibrary.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoLibrary.rawValue) }
    }

    /// Whether to show Computer in the Go menu.
    /// Default: `false`
    var showGoComputer: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoComputer.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoComputer.rawValue) }
    }

    /// Whether to show AirDrop in the Go menu.
    /// Default: `false`
    var showGoAirDrop: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoAirDrop.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoAirDrop.rawValue) }
    }

    /// Whether to show Network in the Go menu.
    /// Default: `false`
    var showGoNetwork: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoNetwork.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoNetwork.rawValue) }
    }

    /// Whether to show iCloud Drive in the Go menu.
    /// Default: `false`
    var showGoiCloudDrive: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoiCloudDrive.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoiCloudDrive.rawValue) }
    }

    /// Whether to show Recent Items in the Go menu.
    /// Default: `false`
    var showGoRecent: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoRecent.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoRecent.rawValue) }
    }

    /// Whether to show Connect to Server in the Go menu.
    /// Default: `false`
    var showGoConnectToServer: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.showGoConnectToServer.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showGoConnectToServer.rawValue) }
    }

    // MARK: - Window Layout Settings

    /// Fixed sidebar width in points.
    /// Default: `0` (use UI fallback)
    var sidebarFixedWidth: Double {
        get { defaults.double(forKey: AdditionalKeys.sidebarFixedWidth) }
        set { defaults.set(newValue, forKey: AdditionalKeys.sidebarFixedWidth) }
    }

    /// Whether the terminal panel was visible.
    /// Default: `false`
    var terminalIsVisible: Bool {
        get { defaults.bool(forKey: AdditionalKeys.terminalIsVisible) }
        set { 
            defaults.set(newValue, forKey: AdditionalKeys.terminalIsVisible)
            notifyDelegates { delegate in
                delegate.settingsStore(self, terminalVisibilityDidChange: newValue)
            }
        }
    }

    // MARK: - Favorites Widget Settings

    /// Saved favorite folders for the Start page widget.
    var favoriteWidgetFolders: [String] {
        get { defaults.array(forKey: AdditionalKeys.favoriteWidgetFolders) as? [String] ?? [] }
        set { defaults.set(newValue, forKey: AdditionalKeys.favoriteWidgetFolders) }
    }

    // MARK: - Storage Analyzer Settings

    /// Last scan path for the Storage Analyzer.
    var storageAnalyzerLastScanPath: String? {
        get { defaults.string(forKey: AdditionalKeys.storageAnalyzerLastScanPath) }
        set { defaults.set(newValue, forKey: AdditionalKeys.storageAnalyzerLastScanPath) }
    }

    // MARK: - Context Menu Settings
    
    /// Whether to show keyboard shortcuts in context menus.
    /// Default: `true`
    var showContextMenuHotkeys: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.showContextMenuHotkeys.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.showContextMenuHotkeys.rawValue) }
    }
    
    /// Whether to hide "Open With" in context menu.
    /// Default: `false`
    var hideOpenWith: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideOpenWith.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideOpenWith.rawValue) }
    }
    
    /// Whether to hide "Get Info" in context menu.
    /// Default: `false`
    var hideGetInfo: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideGetInfo.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideGetInfo.rawValue) }
    }
    
    /// Whether to hide "Copy" in context menu.
    /// Default: `false`
    var hideCopy: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideCopy.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideCopy.rawValue) }
    }
    
    /// Whether to hide "Cut" in context menu.
    /// Default: `false`
    var hideCut: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideCut.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideCut.rawValue) }
    }
    
    /// Whether to hide "Paste" in context menu.
    /// Default: `false`
    var hidePaste: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hidePaste.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hidePaste.rawValue) }
    }
    
    /// Whether to hide "Rename" in context menu.
    /// Default: `false`
    var hideRename: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideRename.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideRename.rawValue) }
    }
    
    /// Whether to hide "Move to Trash" in context menu.
    /// Default: `false`
    var hideMoveToTrash: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideMoveToTrash.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideMoveToTrash.rawValue) }
    }
    
    /// Whether to hide "New Folder" in context menu.
    /// Default: `false`
    var hideNewFolder: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideNewFolder.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideNewFolder.rawValue) }
    }
    
    /// Whether to hide "Show in Finder" in context menu.
    /// Default: `false`
    var hideShowInFinder: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hideShowInFinder.rawValue) }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.hideShowInFinder.rawValue) }
    }
    
    // MARK: - Column Visibility
    
    /// Dictionary storing column visibility preferences.
    /// Key: Column identifier, Value: Visibility
    var columnVisibility: [String: Bool] {
        get { defaults.dictionary(forKey: UserDefaults.Keys.columnVisibility.rawValue) as? [String: Bool] ?? [:] }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.columnVisibility.rawValue) }
    }
    
    // MARK: - Hidden Files State
    
    /// Current hidden files visibility state.
    /// Default: `false`
    var hiddenFilesState: Bool {
        get { defaults.bool(forKey: UserDefaults.Keys.hiddenFilesState.rawValue) }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.hiddenFilesState.rawValue)
            notifyDelegates { delegate in
                delegate.settingsStore(self, hiddenFilesStateDidChange: newValue)
            }
        }
    }

    // MARK: - Settings Placement
    
    /// Whether to open settings in a tab instead of a window.
    /// Default: `true`
    var openSettingsInTab: Bool {
        get { defaults.object(forKey: UserDefaults.Keys.openSettingsInTab.rawValue) as? Bool ?? true }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.openSettingsInTab.rawValue) }
    }

    // MARK: - Data Source Settings

    /// Dictionary storing per-folder sort preferences.
    /// Key: Folder path, Value: "ColumnName|asc/desc"
    internal var folderSortPreferences: [String: String] {
        get { defaults.dictionary(forKey: UserDefaults.Keys.folderSortPreferences.rawValue) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.folderSortPreferences.rawValue) }
    }

    // MARK: - Sidebar Favorites
    
    /// List of paths favorited in the sidebar.
    /// Default: `[]` (will be populated by SidebarViewController logic if empty)
    /// Key: "SidebarFavorites"
    var sidebarFavorites: [String] {
        get { defaults.array(forKey: UserDefaults.Keys.sidebarFavorites.rawValue) as? [String] ?? [] }
        set { defaults.set(newValue, forKey: UserDefaults.Keys.sidebarFavorites.rawValue) }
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
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.globalFolderColor.rawValue)
            notifyDelegates { $0.settingsStoreDidUpdateGlobalFolderColor(self) }
        }
    }

    /// Legacy support for global folder color stored as Hex string.
    /// Key: UserDefaults.Keys.globalFolderColor
    var globalFolderColorHex: String? {
        get { defaults.string(forKey: UserDefaults.Keys.globalFolderColor.rawValue) }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.globalFolderColor.rawValue) 
            notifyDelegates { $0.settingsStoreDidUpdateGlobalFolderColor(self) }
        }
    }
    
    /// Custom folder colors.
    /// Key: "GlobalFolderColors"
    var folderColors: [String: String] {
        get { defaults.dictionary(forKey: UserDefaults.Keys.globalFolderColors.rawValue) as? [String: String] ?? [:] }
        set { 
            defaults.set(newValue, forKey: UserDefaults.Keys.globalFolderColors.rawValue) 
            notifyDelegates { $0.settingsStoreDidUpdateGlobalFolderColor(self) }
        }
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
        get { defaults.data(forKey: AdditionalKeys.operationMetricsLog) }
        set { defaults.set(newValue, forKey: AdditionalKeys.operationMetricsLog) }
    }

    // MARK: - Utility Methods
    
    /// Resets all settings to their default values.
    ///
    /// **Warning:** This operation cannot be undone.
    func resetToDefaults() {
        for key in UserDefaults.Keys.allCases {
            defaults.removeObject(forKey: key.rawValue)
        }
        // Settings that are stored under ad-hoc keys rather than `UserDefaults.Keys`.
        for key in SettingsPortability.additionalKeys {
            defaults.removeObject(forKey: key)
        }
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

    func setValue(_ value: Any?, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    
    func removeValue(forKey key: String) {
        defaults.removeObject(forKey: key)
    }
}

// MARK: - Settings import / export

/// Single, validated implementation of settings export and import.
///
/// Import only accepts known preference keys with a value of the same kind as the
/// current one, so a settings file can neither plant arbitrary `UserDefaults` keys
/// (menu key-equivalents, language, ...) nor overwrite the granted-folder allow-list.
/// Export converts `Data` values to base64 because `JSONSerialization` raises an
/// uncatchable Objective-C exception for them.
enum SettingsPortability {
    /// Keys stored outside `UserDefaults.Keys` that are still user preferences.
    static let additionalKeys: [String] = [
        UserDefaults.Keys.sidebarFavorites.rawValue,
        UserDefaults.Keys.globalFolderColors.rawValue
    ]

    /// Permission state is deliberately never exported or imported.
    private static let excludedKeys: Set<String> = [
        UserDefaults.Keys.grantedDirectoriesPaths.rawValue,
        UserDefaults.Keys.grantedDirectoryBookmarks.rawValue,
        UserDefaults.Keys.grantedDirectoryBookmarksMigrated.rawValue
    ]

    static var allowedKeys: Set<String> {
        Set(UserDefaults.Keys.allCases.map { $0.rawValue })
            .subtracting(excludedKeys)
    }

    private static let dataMarker = "__mfe_data_base64__"

    enum PortabilityError: LocalizedError {
        case invalidFormat
        var errorDescription: String? { "Invalid settings file format" }
    }

    // MARK: Export

    static func exportData(from store: SettingsStoreProtocol) throws -> Data {
        var snapshot: [String: Any] = [:]
        for key in allowedKeys.sorted() {
            guard let value = store.value(forKey: key), let safe = jsonSafe(value) else { continue }
            snapshot[key] = safe
        }
        guard JSONSerialization.isValidJSONObject(snapshot) else { throw PortabilityError.invalidFormat }
        return try JSONSerialization.data(withJSONObject: snapshot, options: [.prettyPrinted, .sortedKeys])
    }

    private static func jsonSafe(_ value: Any) -> Any? {
        switch value {
        case let data as Data:
            return [dataMarker: data.base64EncodedString()]
        case let number as NSNumber:
            return number.doubleValue.isFinite ? number : nil
        case let string as String:
            return string
        case let array as [Any]:
            return array.compactMap { jsonSafe($0) }
        case let dictionary as [String: Any]:
            return dictionary.compactMapValues { jsonSafe($0) }
        default:
            return nil // Date, URL, ... are not part of the portable format
        }
    }

    private static func decoded(_ value: Any) -> Any? {
        switch value {
        case is NSNull:
            return nil
        case let dictionary as [String: Any]:
            if dictionary.count == 1, let encoded = dictionary[dataMarker] as? String {
                return Data(base64Encoded: encoded)
            }
            return dictionary.compactMapValues { decoded($0) }
        case let array as [Any]:
            return array.compactMap { decoded($0) }
        default:
            return value
        }
    }

    // MARK: Import

    /// Applies the recognised, type-compatible entries of `data` to `store`.
    /// - Returns: the keys that were applied and the keys that were ignored.
    @discardableResult
    static func importData(_ data: Data, into store: SettingsStoreProtocol) throws -> (applied: [String], ignored: [String]) {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PortabilityError.invalidFormat
        }
        let allowed = allowedKeys
        var applied: [String] = []
        var ignored: [String] = []

        for (key, raw) in object.sorted(by: { $0.key < $1.key }) {
            guard allowed.contains(key), let value = decoded(raw), isCompatible(value, with: store.value(forKey: key)) else {
                ignored.append(key)
                continue
            }
            store.setValue(value, forKey: key)
            applied.append(key)
        }
        return (applied, ignored)
    }

    /// A key with no current value accepts any property-list type; otherwise the kind must match.
    private static func isCompatible(_ new: Any, with current: Any?) -> Bool {
        guard let current else { return true }
        switch (new, current) {
        case (is Data, is Data), (is String, is String), (is NSNumber, is NSNumber),
             (is [Any], is [Any]), (is [String: Any], is [String: Any]):
            return true
        default:
            return false
        }
    }

    // MARK: - Codable Snapshot Model

    struct SettingsSnapshot: Codable {
        let schemaVersion: Int
        let values: [String: CodableSettingValue]

        init(schemaVersion: Int = 1, values: [String: CodableSettingValue]) {
            self.schemaVersion = schemaVersion
            self.values = values
        }
    }

    enum CodableSettingValue: Codable {
        case string(String)
        case bool(Bool)
        case int(Int)
        case double(Double)
        case data(Data)
        case stringArray([String])
        case stringDictionary([String: String])

        init?(anyValue: Any) {
            switch anyValue {
            case let s as String:
                self = .string(s)
            case let b as Bool:
                self = .bool(b)
            case let i as Int:
                self = .int(i)
            case let d as Double:
                self = .double(d)
            case let dt as Data:
                self = .data(dt)
            case let sa as [String]:
                self = .stringArray(sa)
            case let sd as [String: String]:
                self = .stringDictionary(sd)
            default:
                return nil
            }
        }

        var unwrappedValue: Any {
            switch self {
            case .string(let s): return s
            case .bool(let b): return b
            case .int(let i): return i
            case .double(let d): return d
            case .data(let dt): return dt
            case .stringArray(let sa): return sa
            case .stringDictionary(let sd): return sd
            }
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let b = try? container.decode(Bool.self) {
                self = .bool(b)
            } else if let i = try? container.decode(Int.self) {
                self = .int(i)
            } else if let d = try? container.decode(Double.self) {
                self = .double(d)
            } else if let s = try? container.decode(String.self) {
                self = .string(s)
            } else if let dt = try? container.decode(Data.self) {
                self = .data(dt)
            } else if let sa = try? container.decode([String].self) {
                self = .stringArray(sa)
            } else if let sd = try? container.decode([String: String].self) {
                self = .stringDictionary(sd)
            } else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported CodableSettingValue")
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .string(let s): try container.encode(s)
            case .bool(let b): try container.encode(b)
            case .int(let i): try container.encode(i)
            case .double(let d): try container.encode(d)
            case .data(let dt): try container.encode(dt)
            case .stringArray(let sa): try container.encode(sa)
            case .stringDictionary(let sd): try container.encode(sd)
            }
        }
    }

    /// Creates a strongly-typed Codable snapshot of all allowed settings.
    static func createSnapshot(from store: SettingsStoreProtocol) -> SettingsSnapshot {
        var values: [String: CodableSettingValue] = [:]
        for key in allowedKeys {
            if let raw = store.value(forKey: key), let val = CodableSettingValue(anyValue: raw) {
                values[key] = val
            }
        }
        return SettingsSnapshot(schemaVersion: 1, values: values)
    }

    /// Applies a Codable snapshot to the store.
    @discardableResult
    static func applySnapshot(_ snapshot: SettingsSnapshot, to store: SettingsStoreProtocol) -> (applied: [String], ignored: [String]) {
        let allowed = allowedKeys
        var applied: [String] = []
        var ignored: [String] = []

        for (key, val) in snapshot.values {
            guard allowed.contains(key) else {
                ignored.append(key)
                continue
            }
            let raw = val.unwrappedValue
            if isCompatible(raw, with: store.value(forKey: key)) {
                store.setValue(raw, forKey: key)
                applied.append(key)
            } else {
                ignored.append(key)
            }
        }
        return (applied, ignored)
    }
}
