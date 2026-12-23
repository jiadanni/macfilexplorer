import Cocoa

/// A specialized SplitPaneViewController that hosts Preferences inside a tab.
/// Staged edits belong to this tab, so closing it discards them.
final class SettingsSplitPaneViewController: SplitPaneViewController {
    private let pending: PendingSettings

    init(pending: PendingSettings = PendingSettings()) {
        self.pending = pending
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Remove any file browser panes added by base implementation
        for item in splitViewItems { removeSplitViewItem(item) }
        for child in children { child.removeFromParent() }

        let panel = SettingsPanelViewController(pending: pending, showsTransferButtons: false)
        panel.onClose = { [weak self] in
            (self?.delegate as? TabBarController)?.closeCurrentTab()
        }
        let item = NSSplitViewItem(viewController: panel)
        item.canCollapse = false
        addSplitViewItem(item)
    }

    // MARK: - Overrides to neutralize file operations
    override func navigateToURL(_ url: URL) { /* No-op in settings tab */ }
    override func cutSelection() { }
    override func copySelection() { }
    override func pasteSelection() { }
    override func setViewMode(_ viewMode: ViewMode) { }
    override func toggleHiddenFiles() { }
    override func isShowingHiddenFiles() -> Bool { return false }
    override func updateZoomLevel(to level: Double) { }
    override func goBack() { }
    override func goForward() { }
}
