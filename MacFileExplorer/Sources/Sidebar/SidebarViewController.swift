import Cocoa

class SidebarViewController: NSViewController, SettingsStoreDelegate {

    weak var delegate: SidebarDelegate?

    // Child View Controllers
    private var favoritesVC: FavoritesViewController!
    private var locationsVC: LocationsViewController!
    private var folderOutlineVC: FolderOutlineViewController!
    
    private let sectionStack = NSStackView()
    private var favoritesContainer: NSView!
    private var locationsContainer: NSView!
    private var folderContainer: NSView!
    /// Sections currently shown above Folders; nil until the first setup.
    private(set) var visibleSections: [SidebarSection]?

    private let settings: SettingsStoreProtocol

    init(settings: SettingsStoreProtocol = SettingsStore.shared) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        self.settings = SettingsStore.shared
        super.init(coder: coder)
    }

    deinit {
        settings.removeDelegate(self)
    }

    override func loadView() {
        view = SidebarMaterialView()
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 600)
        setupUI()
    }
    
    private func setupUI() {
        // One scroll view for all sections, so nothing is cut off and no gaps appear.
        sectionStack.orientation = .vertical
        sectionStack.alignment = .leading
        sectionStack.spacing = SidebarMetrics.sectionSpacing
        sectionStack.translatesAutoresizingMaskIntoConstraints = false
        let content = FlippedView()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(sectionStack)

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = content
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            content.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            content.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            sectionStack.topAnchor.constraint(equalTo: content.topAnchor),
            sectionStack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sectionStack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            sectionStack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -SidebarMetrics.sectionSpacing)
        ])

        favoritesVC = FavoritesViewController(settings: settings)
        favoritesVC.delegate = self
        favoritesContainer = makeSection(title: L10n.text("Favorites"), content: favoritesVC)

        locationsVC = LocationsViewController(settings: settings)
        locationsVC.delegate = self
        locationsContainer = makeSection(title: L10n.text("Locations"), content: locationsVC)

        folderOutlineVC = FolderOutlineViewController(settings: settings)
        folderOutlineVC.delegate = self
        folderContainer = makeSection(title: L10n.text("Folders"), content: folderOutlineVC)

        applySectionSettings()
        settings.addDelegate(self)
    }

    /// A header above the content of a child view controller.
    private func makeSection(title: String, content: NSViewController) -> NSView {
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [createSectionHeader(title: title), content.view])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    // MARK: - Section visibility and order

    func settingsStore(_ settingsStore: SettingsStoreProtocol, didChangeValuesForKeys keys: Set<UserDefaults.Keys>) {
        if !keys.isDisjoint(with: [.showFavorites, .showLocations, .sidebarOrder]) { applySectionSettings() }
    }

    /// Rebuilds the section list if the settings ask for a different one.
    private func applySectionSettings() {
        let sections = SidebarSection.visible(in: settings)
        guard sections != visibleSections else { return }
        visibleSections = sections

        sectionStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for container in sections.map(container(for:)) + [folderContainer!] {
            sectionStack.addArrangedSubview(container)
            container.widthAnchor.constraint(equalTo: sectionStack.widthAnchor).isActive = true
        }
    }

    private func container(for section: SidebarSection) -> NSView {
        switch section {
        case .favorites: return favoritesContainer
        case .locations: return locationsContainer
        }
    }

    private func createSectionHeader(title: String) -> NSView {
        let headerView = NSView()
        headerView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: title)
        label.font = AppDesignSystem.Typography.sidebarHeader
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setAccessibilityRole(.staticText)
        headerView.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: SidebarMetrics.iconLeading),
            label.bottomAnchor.constraint(equalTo: headerView.bottomAnchor, constant: -4),
            headerView.heightAnchor.constraint(equalToConstant: SidebarMetrics.headerHeight),
            headerView.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
        ])

        return headerView
    }

    // Public method forwarding
    /// Expands the folder outline to show the specified directory.
    /// - Parameters:
    ///   - url: The directory URL to expand to
    ///   - force: If true, bypasses the expandSidebarToCurrentDirectory setting check
    func expandToCurrentDirectory(url: URL, force: Bool = false) {
        folderOutlineVC.expandToCurrentDirectory(url: url, force: force)
    }
    
    // Forwarding addFavorite (if used externally)
    func addFavorite(item: FileItem) {
        favoritesVC.addFavorite(item: item)
    }
}

// Conform to SidebarDelegate to pass events up
extension SidebarViewController: SidebarDelegate {
    func sidebarDidSelectLocation(_ url: URL) {
        delegate?.sidebarDidSelectLocation(url)
    }
}
