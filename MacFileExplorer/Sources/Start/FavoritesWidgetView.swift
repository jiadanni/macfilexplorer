//
//  FavoritesWidgetView.swift
//  MacFileExplorer
//
//  Pinned folders for Start Page
//

import Cocoa

class FavoritesWidgetView: StartWidgetView {

    private let settingsStore: SettingsStoreProtocol

    private struct FavoriteFolderEntry {
        let name: String
        let icon: String
        let url: URL
    }

    private var defaultFolders: [FavoriteFolderEntry] = []

    init(settings: SettingsStoreProtocol = SettingsStore.shared) {
        settingsStore = settings
        super.init(title: L10n.text("Pinned Folders"), icon: AppDesignSystem.Icons.folder, dismissible: false)
        setupDefaultFolders()
        setupContent()
    }

    required init?(coder: NSCoder) {
        settingsStore = SettingsStore.shared
        super.init(coder: coder)
        setupDefaultFolders()
        setupContent()
        widgetTitle = L10n.text("Pinned Folders")
    }

    private func setupDefaultFolders() {
        // If no folders are saved, use root as default
        let savedPaths = settingsStore.favoriteWidgetFolders
        defaultFolders = (savedPaths.isEmpty ? ["/"] : savedPaths).map { Self.entry(for: URL(fileURLWithPath: $0)) }
    }

    private static func entry(for url: URL) -> FavoriteFolderEntry {
        FavoriteFolderEntry(name: FileManager.default.displayName(atPath: url.path), icon: AppDesignSystem.Icons.folder, url: url)
    }

    /// Adds a folder to the end of the list, unless it is already there.
    func addFolder(url: URL) {
        let path = url.standardizedFileURL.path
        guard !defaultFolders.contains(where: { $0.url.standardizedFileURL.path == path }) else { return }
        defaultFolders.append(Self.entry(for: url))
        saveFolders()
    }

    private func removeFolder(at index: Int) {
        guard defaultFolders.indices.contains(index) else { return }
        defaultFolders.remove(at: index)
        saveFolders()
    }

    private func saveFolders() {
        settingsStore.favoriteWidgetFolders = defaultFolders.map { $0.url.path }
        // An empty list falls back to the root folder.
        setupDefaultFolders()
        rebuildContent()
    }

    private func rebuildContent() {
        // Clear existing content
        contentView.subviews.forEach { $0.removeFromSuperview() }

        // Rebuild
        setupContent()
    }

    override func setupContent() {
        let folders = defaultFolders.enumerated().map { index, folder in
            let tile = StartTileButton(title: folder.name, symbolName: folder.icon, target: self, action: #selector(folderCardTapped(_:)))
            tile.tag = index
            tile.toolTip = folder.url.path
            tile.menu = createFolderMenu(index: index)
            return tile
        }
        let addTile = StartTileButton(title: L10n.text("Add Folder…"), symbolName: AppDesignSystem.Icons.addFolder,
                                      target: self, action: #selector(addFavoriteTapped))
        contentView.addFilling(StartTileButton.grid(of: folders + [addTile]))
    }

    private func createFolderMenu(index: Int) -> NSMenu {
        let menu = NSMenu()
        let item = menu.addItem(withTitle: L10n.text("Remove from Favorites"), action: #selector(removeFolderTapped(_:)), keyEquivalent: "")
        item.target = self
        item.tag = index
        return menu
    }

    @objc private func removeFolderTapped(_ sender: NSMenuItem) {
        removeFolder(at: sender.tag)
    }

    @objc private func folderCardTapped(_ sender: NSButton) {
        let index = sender.tag
        guard index >= 0, index < defaultFolders.count else { return }
        let url = defaultFolders[index].url

        // Check if we have permission
        let hasPermission = FileManager.default.isReadableFile(atPath: url.path)

        if hasPermission {
            // Open immediately
            delegate?.widgetDidRequestAction(.openFolder(url), widget: self)
        } else {
            // Request permission with explanation
            delegate?.widgetDidRequestAction(.requestPermission(folder: url), widget: self)
        }
    }

    @objc private func addFavoriteTapped() {
        debugLog("FavoritesWidget: addFavoriteTapped called")
        debugLog("FavoritesWidget: delegate is \(delegate == nil ? "nil" : "set")")
        delegate?.widgetDidRequestAction(.addFavorite, widget: self)
    }
}
