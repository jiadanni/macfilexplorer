//
//  FavoritesWidgetView.swift
//  MacFileExplorer
//
//  Favorites widget for Start Page showing device name and root folder
//

import Cocoa

class FavoritesWidgetView: StartWidgetView {

    private var addButton: NSView!
    private let settingsStore: SettingsStoreProtocol

    private struct FavoriteFolderEntry {
        let name: String
        let icon: String
        let url: URL
    }

    private var defaultFolders: [FavoriteFolderEntry] = []

    init(settings: SettingsStoreProtocol = SettingsStore.shared) {
        settingsStore = settings
        // Get device name/hostname
        let deviceName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        super.init(title: deviceName, icon: AppDesignSystem.Icons.folder, dismissible: false)
        setupDefaultFolders()
        setupContent()
    }

    required init?(coder: NSCoder) {
        settingsStore = SettingsStore.shared
        super.init(coder: coder)
        setupDefaultFolders()
        setupContent()
        // Update title with device name after initialization
        let deviceName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        widgetTitle = deviceName
    }

    private func setupDefaultFolders() {
        // If no folders are saved, use root as default
        let savedPaths = settingsStore.favoriteWidgetFolders
        defaultFolders = (savedPaths.isEmpty ? ["/"] : savedPaths).map { Self.entry(for: URL(fileURLWithPath: $0)) }
    }

    private static func entry(for url: URL) -> FavoriteFolderEntry {
        let name = url.lastPathComponent.isEmpty ? "/" : url.lastPathComponent
        return FavoriteFolderEntry(name: name, icon: AppDesignSystem.Icons.folder, url: url)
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
        // Use stack view for better layout control
        let containerStack = NSStackView()
        containerStack.orientation = .horizontal
        containerStack.spacing = AppDesignSystem.Spacing.md
        containerStack.alignment = .top
        containerStack.distribution = .fill
        containerStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(containerStack)
        
        // Create folder cards
        for (index, folder) in defaultFolders.enumerated() {
            let card = createFolderCard(name: folder.name, icon: folder.icon, index: index)
            containerStack.addArrangedSubview(card)
        }
        
        // Add "Add Favorite" button
        addButton = createAddFavoriteCard()
        containerStack.addArrangedSubview(addButton)

        NSLayoutConstraint.activate([
            containerStack.topAnchor.constraint(equalTo: contentView.topAnchor),
            containerStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            containerStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            containerStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
    }

    private func createFolderCard(name: String, icon: String, index: Int) -> NSView {
        let card = NSView()
        // Layer-backing disabled to allow button clicks to work properly
        card.wantsLayer = false

        // Icon
        let iconView = NSImageView()
        if let sysImage = NSImage.mfeSymbol(named: icon, accessibilityDescription: name) {
            let useGrayscale = settingsStore.useGrayscaleIcons
            iconView.image = useGrayscale ? sysImage.grayscale() : sysImage
            iconView.contentTintColor = useGrayscale ? NSColor.secondaryLabelColor : AppDesignSystem.Colors.accent
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false

        // Label
        let label = AppDesignSystem.createLabel(text: name, style: .body)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        // Button overlay for click handling
        let button = NSButton()
        button.title = ""
        button.bezelStyle = .regularSquare
        button.isBordered = false
        button.setButtonType(.momentaryPushIn)
        button.target = self
        button.action = #selector(folderCardTapped(_:))
        button.tag = index
        button.translatesAutoresizingMaskIntoConstraints = false
        button.toolTip = defaultFolders[index].url.path
        button.menu = createFolderMenu(index: index)
        button.setAccessibilityLabel(name)
        button.setAccessibilityRole(.button)

        card.addSubview(iconView)
        card.addSubview(label)
        card.addSubview(button)

        // Keep the cards flexible so the window can resize horizontally
        card.setContentHuggingPriority(.defaultLow, for: .horizontal)
        card.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: card.topAnchor, constant: AppDesignSystem.Spacing.md),
            iconView.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 32),
            iconView.heightAnchor.constraint(equalToConstant: 32),

            label.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: AppDesignSystem.Spacing.sm),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: AppDesignSystem.Spacing.sm),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -AppDesignSystem.Spacing.sm),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -AppDesignSystem.Spacing.md),

            button.topAnchor.constraint(equalTo: card.topAnchor),
            button.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            button.bottomAnchor.constraint(equalTo: card.bottomAnchor),

            // Fixed height only; width must flex with window resizing
            card.heightAnchor.constraint(equalToConstant: 100)
        ])

        // Hover effect
        let trackingArea = NSTrackingArea(
            rect: card.bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: card,
            userInfo: ["button": button]
        )
        card.addTrackingArea(trackingArea)

        return card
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

    private func createAddFavoriteCard() -> NSView {
        let card = NSView()
        // Layer-backing disabled to allow button clicks to work properly
        card.wantsLayer = false

        // Plus icon
        let iconView = NSImageView()
        if let sysImage = NSImage.mfeSymbol(named: AppDesignSystem.Icons.addFolder, accessibilityDescription: "Add Folder") {
            let useGrayscale = settingsStore.useGrayscaleIcons
            iconView.image = useGrayscale ? sysImage.grayscale() : sysImage
        }
        iconView.contentTintColor = AppDesignSystem.Colors.accent
        iconView.translatesAutoresizingMaskIntoConstraints = false

        // Label
        let label = AppDesignSystem.createLabel(text: L10n.text("Add to Folder"), style: .body)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        // Button
        let button = NSButton()
        button.title = ""
        button.bezelStyle = .regularSquare
        button.isBordered = false
        button.setButtonType(.momentaryPushIn)
        button.target = self
        button.action = #selector(addFavoriteTapped)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setAccessibilityLabel(L10n.text("Add favorite folder"))
        button.setAccessibilityRole(.button)

        card.addSubview(iconView)
        card.addSubview(label)
        card.addSubview(button)

        // Keep the cards flexible so the window can resize horizontally
        card.setContentHuggingPriority(.defaultLow, for: .horizontal)
        card.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: card.topAnchor, constant: AppDesignSystem.Spacing.md),
            iconView.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 32),
            iconView.heightAnchor.constraint(equalToConstant: 32),

            label.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: AppDesignSystem.Spacing.sm),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: AppDesignSystem.Spacing.sm),
            label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -AppDesignSystem.Spacing.sm),
            label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -AppDesignSystem.Spacing.md),

            button.topAnchor.constraint(equalTo: card.topAnchor),
            button.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            button.bottomAnchor.constraint(equalTo: card.bottomAnchor),

            // Fixed height only; width must flex with window resizing
            card.heightAnchor.constraint(equalToConstant: 100)
        ])

        return card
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
