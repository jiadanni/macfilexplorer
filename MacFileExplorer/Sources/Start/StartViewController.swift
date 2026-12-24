//
//  StartViewController.swift
//  MacFileExplorer
//
//  Main Start Page controller
//

import Cocoa

protocol StartViewControllerDelegate: AnyObject {
    func startViewDidRequestNavigate(to url: URL)
    func startViewDidRequestOpenSettings()
}

class StartViewController: NSViewController {

    // MARK: - Properties

    weak var delegate: StartViewControllerDelegate?

    private var scrollView: NSScrollView!
    private var contentStackView: NSStackView!

    // Widgets
    private var favoritesWidget: FavoritesWidgetView!
    private var quickActionsWidget: QuickActionsWidgetView!
    private var gettingStartedWidget: GettingStartedWidgetView?
    private var storageWidget: StorageOverviewWidgetView?
    private let settingsStore: SettingsStoreProtocol
    private var isEjecting = false

    init(settings: SettingsStoreProtocol = SettingsStore.shared) {
        settingsStore = settings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        settingsStore = SettingsStore.shared
        super.init(coder: coder)
    }

    // MARK: - Lifecycle

    override func loadView() {
        // Create a custom view that doesn't impose size constraints
        let customView = ChromeSurfaceView(fillColor: AppDesignSystem.Chrome.contentBackground)
        customView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        customView.setContentHuggingPriority(.defaultLow, for: .vertical)
        customView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view = customView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        setupWidgets()
        observePermissions()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        refreshWidgets()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Setup

    private func setupUI() {
        // Ensure the view can resize freely
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // Scroll view for content
        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        scrollView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.addSubview(scrollView)

        // Content stack inside a container view to avoid locking scroll/document sizing
        let contentView = FlippedView()
        contentView.translatesAutoresizingMaskIntoConstraints = false

        contentStackView = NSStackView()
        contentStackView.orientation = .vertical
        contentStackView.spacing = AppDesignSystem.Spacing.gridSpacing
        contentStackView.alignment = .leading
        contentStackView.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(contentStackView)
        scrollView.documentView = contentView

        // Fill narrow windows; stop growing at a comfortable reading width in wide ones.
        let fillWidth = contentStackView.widthAnchor.constraint(equalTo: contentView.widthAnchor, constant: -AppDesignSystem.Spacing.xl * 2)
        fillWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            // Pin the document container to the scroll view's contentView
            contentView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            // Make the document container match the visible width (no horizontal scrolling)
            contentView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            // Stack inside the content container with padding
            contentStackView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: AppDesignSystem.Spacing.xl),
            contentStackView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            contentStackView.widthAnchor.constraint(lessThanOrEqualToConstant: AppDesignSystem.Layout.maxContentWidth),
            fillWidth,
            contentStackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -AppDesignSystem.Spacing.xxl)
        ])
    }

    private func setupWidgets() {
        if !settingsStore.dismissedWelcome {
            let widget = GettingStartedWidgetView()
            widget.delegate = self
            addWidget(widget)
            gettingStartedWidget = widget
        }

        favoritesWidget = FavoritesWidgetView(settings: settingsStore)
        favoritesWidget.delegate = self
        addWidget(favoritesWidget)

        quickActionsWidget = QuickActionsWidgetView()
        quickActionsWidget.delegate = self
        addWidget(quickActionsWidget)

        addStorageWidgetIfPossible()
    }

    private func addWidget(_ widget: StartWidgetView) {
        widget.translatesAutoresizingMaskIntoConstraints = false
        contentStackView.addArrangedSubview(widget)

        // Widgets should fill the stack view width
        NSLayoutConstraint.activate([
            widget.leadingAnchor.constraint(equalTo: contentStackView.leadingAnchor),
            widget.trailingAnchor.constraint(equalTo: contentStackView.trailingAnchor)
        ])

        widget.animateIn()
    }

    private func observePermissions() {
        // Permissions are changed in System Settings, so look again when the user comes back.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc private func applicationDidBecomeActive() {
        // Off-screen tabs refresh in viewWillAppear.
        if view.window != nil { refreshWidgets() }
    }

    private func refreshWidgets() {
        addStorageWidgetIfPossible()
        storageWidget?.refresh()
    }

    private func addStorageWidgetIfPossible() {
        guard storageWidget == nil, FileManager.default.isReadableFile(atPath: NSHomeDirectory()) else { return }
        let widget = StorageOverviewWidgetView()
        widget.delegate = self
        addWidget(widget)
        storageWidget = widget
    }

    // MARK: - Actions

    private func handleOpenFolder(_ url: URL) {
        // Open in a new tab instead of navigating
        if let tabBarController = parent as? TabBarController {
            tabBarController.openInNewTab(url: url)
        } else {
            // Fallback to navigation if tab controller not found
            delegate?.startViewDidRequestNavigate(to: url)
        }
    }

    private func handleRequestPermission(folder: URL?) {
        guard let folder = folder else { return }

        ContextualPermissionManager.shared.requestFolderAccess(
            folder: folder,
            reason: "\(AppConfig.appName) needs access to your \(folder.lastPathComponent) folder to open it here."
        ) { [weak self] granted in
            if granted {
                self?.handleOpenFolder(folder)
            }
        }
    }

    private func handleAddFavorite() {
        ContextualPermissionManager.shared.requestCustomFolder { [weak self] url in
            if let url = url {
                // Add to the Favorites widget on the Start page
                self?.favoritesWidget?.addFolder(url: url)
            }
        }
    }

    private func handleOpenStorageAnalyzer() {
        // Navigate up to find the SplitViewController and open Storage Analyzer in a tab
        if let tabBarController = parent as? TabBarController {
            tabBarController.openStorageAnalyzerTab()
        } else if let splitVC = view.window?.contentViewController as? SplitViewController {
            splitVC.openStorageAnalyzerTab()
        }
    }

    private func handleNewFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = L10n.text("Choose a location to create a new folder")
        panel.prompt = L10n.text("Choose Location")

        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let parentURL = panel.url else { return }
            // Let the panel close before the name dialog opens.
            Task { @MainActor in
                guard let name = FileBrowserDialogHelper.showNewFolderDialog() else { return }
                self?.createFolder(named: name, in: parentURL)
            }
        }
        if let window = view.window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    /// Creates the folder and opens it, or shows why it could not be created.
    func createFolder(named name: String, in parentURL: URL) {
        do {
            let (newURL, _) = try FileOperationService.createFolder(in: parentURL, name: name)
            handleOpenFolder(newURL)
        } catch {
            ErrorPresenter.presentError(error.localizedDescription, title: L10n.text("Create New Folder"), window: view.window)
        }
    }

    private func handleOpenTerminal() {
        // Open terminal at home directory
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let terminalURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        if #available(macOS 11.0, *) {
            NSWorkspace.shared.open([homeURL], withApplicationAt: terminalURL, configuration: NSWorkspace.OpenConfiguration())
        } else {
            _ = NSWorkspace.shared.openFile(homeURL.path, withApplication: terminalURL.path)
        }
    }

    private func handleEjectAll() {
        guard !isEjecting else { return }
        isEjecting = true
        Task { @MainActor [weak self] in
            defer { self?.isEjecting = false }
            let volumes = await Task.detached(priority: .userInitiated) {
                MountedVolume.ejectAllCandidates(in: MountedVolume.loadAll())
            }.value
            guard let self, await self.confirmEject(volumes) else { return }

            let failures = await Task.detached(priority: .userInitiated) { MountedVolume.eject(volumes) }.value
            ErrorPresenter.present(failures: failures, title: L10n.text("Some volumes could not be ejected"), window: self.view.window)
        }
    }

    /// Names the volumes and asks before ejecting. Says so if there is nothing to eject.
    private func confirmEject(_ volumes: [MountedVolume]) async -> Bool {
        let alert = NSAlert()
        guard !volumes.isEmpty else {
            alert.messageText = L10n.text("There are no external volumes to eject")
            alert.addButton(withTitle: L10n.text("OK"))
            await present(alert)
            return false
        }
        alert.messageText = L10n.text("Eject all external volumes?")
        alert.informativeText = volumes.map { "• \($0.name)" }.joined(separator: "\n")
        alert.addButton(withTitle: L10n.text("Eject All"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        return await present(alert) == .alertFirstButtonReturn
    }

    @discardableResult
    private func present(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        guard let window = view.window else { return alert.runModal() }
        return await alert.beginSheetModal(for: window)
    }
}

// MARK: - StartWidgetDelegate
extension StartViewController: StartWidgetDelegate {
    func widgetDidRequestAction(_ action: StartWidgetAction, widget: StartWidgetView) {
        switch action {
        case .openFolder(let url):
            handleOpenFolder(url)

        case .requestPermission(let folder):
            handleRequestPermission(folder: folder)

        case .openStorageAnalyzer:
            handleOpenStorageAnalyzer()

        case .openSettings:
            delegate?.startViewDidRequestOpenSettings()

        case .addFavorite:
            handleAddFavorite()

        case .openTerminal:
            handleOpenTerminal()

        case .ejectAll:
            handleEjectAll()

        case .newFolder:
            handleNewFolder()
        }
    }

    func widgetDidRequestNavigation(to url: URL) {
        delegate?.startViewDidRequestNavigate(to: url)
    }

    func widgetDidRequestDismiss(_ widget: StartWidgetView) {
        if widget === gettingStartedWidget {
            settingsStore.dismissedWelcome = true
        }

        widget.animateOut { [weak self] in
            if self?.contentStackView.arrangedSubviews.firstIndex(of: widget) != nil {
                self?.contentStackView.removeArrangedSubview(widget)
            }
        }
    }
}
