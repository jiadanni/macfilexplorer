import Cocoa
import Foundation

final class SettingsContentView: NSView {
    override var isFlipped: Bool { true }
}

extension NSScrollView {
    func scrollToTop() {
        layoutSubtreeIfNeeded()
        documentView?.layoutSubtreeIfNeeded()

        let targetY: CGFloat
        if let documentView {
            if documentView.isFlipped {
                targetY = 0
            } else {
                targetY = max(0, documentView.bounds.height - contentView.bounds.height)
            }
        } else {
            targetY = 0
        }

        contentView.scroll(to: NSPoint(x: 0, y: targetY))
        reflectScrolledClipView(contentView)
    }
}

final class SettingsViewController: NSSplitViewController, SettingsSidebarDelegate {
    private let pending: PendingSettings
    let transferPresenter: SettingsTransferPresenter
    private(set) var currentSection: SettingsSection = .general

    init(pending: PendingSettings = PendingSettings()) {
        self.pending = pending
        transferPresenter = SettingsTransferPresenter(pending: pending)
        super.init(nibName: nil, bundle: nil)
        transferPresenter.onStoreReplaced = { [weak self] in self?.reloadCurrentSection() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
    }

    private func setupUI() {
        splitView.isVertical = true // Vertical divider for sidebar on left, content on right
        splitView.dividerStyle = .thin

        // Sidebar for navigation
        let sidebarVC = SettingsSidebarViewController()
        sidebarVC.delegate = self
        let sidebarItem = NSSplitViewItem(viewController: sidebarVC)
        sidebarItem.minimumThickness = 150
        sidebarItem.maximumThickness = 250
        sidebarItem.canCollapse = false
        addSplitViewItem(sidebarItem)

        addContentItem(for: currentSection)
    }

    private func addContentItem(for section: SettingsSection) {
        let contentItem = NSSplitViewItem(viewController: makeContentViewController(for: section))
        contentItem.minimumThickness = 400
        addSplitViewItem(contentItem)
    }

    private func makeContentViewController(for section: SettingsSection) -> NSViewController {
        switch section {
        case .general: return GeneralSettingsViewController(pending: pending)
        case .appearance: return AppearanceSettingsViewController(pending: pending)
        case .tabs: return TabsSettingsViewController(pending: pending)
        case .toolbar: return ToolbarSettingsViewController(pending: pending)
        case .storage: return StorageSettingsViewController()
        case .fileOperations: return FileOperationsSettingsViewController(pending: pending)
        case .goMenu: return GoMenuSettingsViewController(pending: pending)
        case .terminal: return TerminalSettingsViewController(pending: pending)
        case .permissions: return PermissionsSettingsViewController()
        case .advanced: return AdvancedSettingsViewController(pending: pending, transferPresenter: transferPresenter)
        case .sidebar: return SidebarSettingsViewController(pending: pending)
        case .contextMenu: return ContextMenuSettingsViewController(pending: pending)
        }
    }

    // MARK: - SettingsSidebarDelegate

    func settingsSidebarDidSelectSection(_ section: SettingsSection) {
        // The second item holds the content; it is missing while the sidebar is being set up.
        guard let oldContentItem = splitViewItems.safe(at: 1) else { return }
        currentSection = section
        removeSplitViewItem(oldContentItem)
        addContentItem(for: section)

        // Always start scrolled to the top when switching sections
        guard let newContentVC = splitViewItems.last?.viewController else { return }
        scrollContentToTop(from: newContentVC.view)
        DispatchQueue.main.async { [weak self, weak newContentVC] in
            guard let view = newContentVC?.view else { return }
            self?.scrollContentToTop(from: view)
        }
    }

    /// Rebuilds the visible pane so its controls match the store and the staged edits.
    func reloadCurrentSection() {
        settingsSidebarDidSelectSection(currentSection)
    }

    private func scrollContentToTop(from root: NSView) {
        if let scrollView = root as? NSScrollView {
            scrollView.scrollToTop()
            return
        }

        for subview in root.subviews {
            scrollContentToTop(from: subview)
        }
    }
}
