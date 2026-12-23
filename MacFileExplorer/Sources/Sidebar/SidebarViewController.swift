import Cocoa

class SidebarViewController: NSViewController {

    weak var delegate: SidebarDelegate?

    // Child View Controllers
    private var favoritesVC: FavoritesViewController!
    private var locationsVC: LocationsViewController!
    private var folderOutlineVC: FolderOutlineViewController!
    
    private let splitView = SidebarSplitView()
    private var favoritesContainer: NSView!
    private var locationsContainer: NSView!
    private var folderContainer: NSView!
    /// Sections currently shown above Folders; nil until the first setup.
    private(set) var visibleSections: [SidebarSection]?
    private var needsSectionLayout = false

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
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        view = ChromeSurfaceView(fillColor: AppDesignSystem.Chrome.barBackground)
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 600)
        setupUI()
    }
    
    private func setupUI() {
        // Sections stay resizable, dividers are invisible
        splitView.isVertical = false
        splitView.dividerStyle = .thin
        splitView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(splitView)

        NSLayoutConstraint.activate([
            splitView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            splitView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            splitView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        favoritesVC = FavoritesViewController(settings: settings)
        favoritesVC.delegate = self
        favoritesContainer = makeSection(title: L10n.text("Favorites"), content: favoritesVC, minimumHeight: 100)

        locationsVC = LocationsViewController(settings: settings)
        locationsVC.delegate = self
        // Volumes are read in the background, so their number is unknown at the first layout.
        locationsVC.onInitialLoad = { [weak self] in self?.resizeSectionsToContent() }
        locationsContainer = makeSection(title: L10n.text("Locations"), content: locationsVC, minimumHeight: 100)

        folderOutlineVC = FolderOutlineViewController(settings: settings)
        folderOutlineVC.delegate = self
        folderContainer = makeSection(title: L10n.text("Folders"), content: folderOutlineVC, minimumHeight: 150)

        applySectionSettings()

        // The Settings window writes these keys straight to UserDefaults.
        NotificationCenter.default.addObserver(self, selector: #selector(defaultsDidChange(_:)), name: UserDefaults.didChangeNotification, object: nil)
    }

    /// A header above the content of a child view controller.
    private func makeSection(title: String, content: NSViewController, minimumHeight: CGFloat) -> NSView {
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        content.view.heightAnchor.constraint(greaterThanOrEqualToConstant: minimumHeight).isActive = true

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

    /// UserDefaults posts this on whichever thread made the change.
    @objc private func defaultsDidChange(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.applySectionSettings() }
    }

    /// Rebuilds the section list if the settings ask for a different one.
    private func applySectionSettings() {
        let sections = SidebarSection.visible(in: settings)
        guard sections != visibleSections else { return }
        visibleSections = sections

        for subview in splitView.arrangedSubviews {
            splitView.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        sections.forEach { splitView.addArrangedSubview(container(for: $0)) }
        splitView.addArrangedSubview(folderContainer)
        // Folders takes up the slack when the window is resized.
        for index in splitView.arrangedSubviews.indices {
            let isFolders = index == sections.count
            splitView.setHoldingPriority(isFolders ? .defaultLow : .defaultLow + 1, forSubviewAt: index)
        }
        resizeSectionsToContent()
    }

    private func container(for section: SidebarSection) -> NSView {
        switch section {
        case .favorites: return favoritesContainer
        case .locations: return locationsContainer
        }
    }

    private func contentHeight(of section: SidebarSection) -> CGFloat {
        switch section {
        case .favorites: return favoritesVC.contentHeight
        case .locations: return locationsVC.contentHeight
        }
    }

    private func resizeSectionsToContent() {
        needsSectionLayout = true
        view.needsLayout = true
    }

    override func viewDidLayout() {
        super.viewDidLayout()

        // Only when the sections changed, to avoid fighting user resizing
        guard needsSectionLayout, splitView.bounds.height > 0 else { return }
        needsSectionLayout = false

        // Each section gets the height of its content, but at most a third of the sidebar.
        let minimumHeight: CGFloat = 100
        let maximumHeight = splitView.bounds.height / 3
        var position: CGFloat = 0
        for (index, section) in (visibleSections ?? []).enumerated() {
            let idealHeight = contentHeight(of: section) + SidebarMetrics.headerHeight + 10
            position += max(minimumHeight, min(maximumHeight, idealHeight))
            splitView.setPosition(position, ofDividerAt: index)
            position += splitView.dividerThickness
        }
    }

    private func createSectionHeader(title: String) -> NSView {
        let headerView = NSView()
        headerView.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: title)
        label.font = AppDesignSystem.Typography.sidebarHeader
        label.textColor = .tertiaryLabelColor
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

/// Split view whose dividers stay draggable but aren't drawn, so the sidebar
/// sections read as one continuous list (per the design).
private final class SidebarSplitView: NSSplitView {
    override var dividerThickness: CGFloat { 6 }
    override func drawDivider(in rect: NSRect) {}
}
