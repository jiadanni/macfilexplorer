import Cocoa
import Quartz

/// Delegate protocol for preview pane coordinator changes.
/// Notifies delegates when visibility, position, or width changes.
protocol FileBrowserPreviewPaneDelegate: AnyObject {
    /// Called when preview pane visibility changes
    func previewPaneVisibilityDidChange(_ isVisible: Bool)

    /// Called when preview pane position changes
    func previewPanePositionDidChange(_ position: String)

    /// Called when preview pane width changes
    func previewPaneWidthDidChange(_ width: CGFloat)
}

/// Type alias for backward compatibility during migration
typealias FileBrowserPreviewPaneObserver = FileBrowserPreviewPaneDelegate

/// Single Source of Truth coordinator for preview pane state.
///
/// This coordinator owns all preview pane state:
/// - isVisible: Boolean visibility state
/// - position: "right" or "bottom" positioning
/// - width: Saved pane width for restoration
///
/// All changes flow through this coordinator and automatically
/// synchronize to SettingsStore for persistence.
class FileBrowserPreviewPaneCoordinator: NSObject, NSSplitViewDelegate {
    weak var delegate: FileBrowserPreviewPaneDelegate?
    
    private var settings: SettingsStoreProtocol
    private weak var parentSplitView: NSSplitView?
    private weak var ownerViewController: NSViewController?
    private(set) var previewPaneViewController: PreviewPaneViewController?
    
    private static let minimumPreviewWidth: CGFloat = 220
    private static let minimumListWidth: CGFloat = 240
    /// True until the saved width has been applied; layout before that must not overwrite it.
    private var isRestoringWidth = false

    /// SSOT: Preview pane visibility
    private(set) var isVisible: Bool = false {
        didSet {
            guard oldValue != isVisible else { return }
            updateSettingsStore()
            delegate?.previewPaneVisibilityDidChange(isVisible)
        }
    }

    /// SSOT: Preview pane position ("right" or "bottom")
    private(set) var position: String = "right" {
        didSet {
            guard oldValue != position else { return }
            updateSettingsStore()
            delegate?.previewPanePositionDidChange(position)
        }
    }

    /// SSOT: Preview pane width (saved on resize)
    private(set) var width: CGFloat = 300 {
        didSet {
            guard oldValue != width && width > 100 else { return }
            updateSettingsStore()
            delegate?.previewPaneWidthDidChange(width)
        }
    }
    
    init(settings: SettingsStoreProtocol = SettingsStore.shared) {
        self.settings = settings
        super.init()
        
        // Initialize from persisted settings
        self.position = settings.previewPanePosition
        self.width = settings.previewPaneWidth
        self.isVisible = settings.previewPaneVisible
    }
    
    /// Initializes preview pane with parent split view reference.
    func setup(in parentSplitView: NSSplitView, owner: NSViewController) {
        self.parentSplitView = parentSplitView
        self.ownerViewController = owner
        parentSplitView.delegate = self

        // Apply initial state
        if isVisible {
            showPreviewPane()
        }
    }
    
    /// Updates SettingsStore with current state (called on every change).
    /// Ensures single source of truth between coordinator and persistence layer.
    private func updateSettingsStore() {
        settings.previewPaneVisible = isVisible
        settings.previewPanePosition = position
        if width > 100 {
            settings.previewPaneWidth = width
        }
    }
    
    /// Shows or hides the preview pane.
    func setPreviewPaneVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        
        if visible {
            showPreviewPane()
        } else {
            hidePreviewPane()
        }
    }
    
    /// Toggles preview pane visibility.
    func togglePreviewPane() {
        setPreviewPaneVisible(!isVisible)
    }
    
    /// Sets preview pane position ("right" or "bottom").
    func setPosition(_ newPosition: String) {
        guard newPosition == "right" || newPosition == "bottom" else { return }
        position = newPosition
    }
    
    /// Sets preview pane width.
    func setWidth(_ newWidth: CGFloat) {
        guard newWidth > 100 else { return }
        width = newWidth
    }
    
    /// Updates preview pane content with selected file.
    func updatePreviewPane(with file: FileItem?) {
        guard isVisible, let previewVC = previewPaneViewController else { return }
        if let file {
            previewVC.previewFile(file)
        } else {
            previewVC.resetPreview()
        }
    }
    
    /// Shows the preview pane if not already visible.
    private func showPreviewPane() {
        guard let parentSplitView = parentSplitView else { return }
        guard previewPaneViewController == nil else { return }
        
        let previewVC = PreviewPaneViewController()
        previewVC.onCloseRequested = { [weak self] in
            self?.setPreviewPaneVisible(false)
        }
        previewPaneViewController = previewVC

        // Ensure proper view-controller containment so lifecycle events are delivered
        ownerViewController?.addChild(previewVC)
        previewVC.view.translatesAutoresizingMaskIntoConstraints = false
        parentSplitView.addArrangedSubview(previewVC.view)

        // Resizing the window changes the file list, not the preview.
        parentSplitView.setHoldingPriority(.defaultLow + 1, forSubviewAt: parentSplitView.arrangedSubviews.count - 1)

        // Restore the saved width once the split view has performed its initial layout
        isRestoringWidth = true
        Task { @MainActor [weak self] in self?.restoreWidth() }
    }

    private func restoreWidth() {
        isRestoringWidth = false
        guard previewPaneViewController != nil, let splitView = parentSplitView, splitView.arrangedSubviews.count > 1 else { return }
        splitView.layoutSubtreeIfNeeded()
        let available = splitView.bounds.width - splitView.dividerThickness
        let previewWidth = max(Self.minimumPreviewWidth, min(width, available / 2))
        splitView.setPosition(available - previewWidth, ofDividerAt: splitView.arrangedSubviews.count - 2)
    }

    /// Hides the preview pane.
    private func hidePreviewPane() {
        guard let previewVC = previewPaneViewController else { return }
        previewVC.view.removeFromSuperview()
        previewVC.removeFromParent()
        previewPaneViewController = nil
    }
    
    // MARK: - NSSplitViewDelegate
    
    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        proposedMinimumPosition + Self.minimumListWidth
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        max(Self.minimumListWidth, proposedMaximumPosition - Self.minimumPreviewWidth)
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard isVisible, !isRestoringWidth, let pv = previewPaneViewController?.view else { return }
        let newWidth = pv.bounds.width
        if newWidth > 100 && newWidth != width {
            width = newWidth
            delegate?.previewPaneWidthDidChange(newWidth)
        }
    }
}
