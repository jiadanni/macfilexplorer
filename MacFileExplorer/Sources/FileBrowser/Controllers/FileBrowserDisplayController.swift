import Cocoa

/// Layouts of the icon-based views, scaled by the zoom level.
@MainActor
final class FileBrowserDisplayController {
    private weak var viewController: FileBrowserViewController?

    init(viewController: FileBrowserViewController) {
        self.viewController = viewController
    }

    static func layout(for viewMode: ViewMode, zoomLevel: Double) -> NSCollectionViewFlowLayout {
        let layout = NSCollectionViewFlowLayout()
        let zoom = CGFloat(zoomLevel)
        if viewMode == .windowsList {
            layout.itemSize = NSSize(width: 150 * zoom, height: 20 * zoom)
            layout.sectionInset = NSEdgeInsets(top: 5, left: 5, bottom: 5, right: 5)
            layout.minimumLineSpacing = 2 * zoom
            layout.minimumInteritemSpacing = 10 * zoom
            layout.scrollDirection = .horizontal
        } else {
            layout.itemSize = NSSize(width: 112 * zoom, height: 104 * zoom)
            layout.sectionInset = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
            layout.minimumLineSpacing = 10 * zoom
            layout.minimumInteritemSpacing = 10 * zoom
            layout.scrollDirection = .vertical
        }
        return layout
    }

    /// Rebuilds the layout after the zoom level changed, keeping the selection.
    func updateCollectionViewForZoom() {
        guard let vc = viewController, let collectionView = vc.collectionView,
              vc.currentViewMode == .icons || vc.currentViewMode == .windowsList else { return }
        let selection = collectionView.selectionIndexPaths
        collectionView.collectionViewLayout = Self.layout(for: vc.currentViewMode, zoomLevel: vc.zoomLevel)
        collectionView.reloadData()
        collectionView.selectionIndexPaths = selection
    }
}
