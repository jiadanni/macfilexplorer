import Cocoa

/// Turns double-clicks in the icon views into "open" requests.
final class FileBrowserGestureHandler: NSObject {
    weak var delegate: FileBrowserGestureHandlerDelegate?

    protocol FileBrowserGestureHandlerDelegate: AnyObject {
        var collectionView: NSCollectionView? { get }
        func recordInteractionClick(row: Int)
        func handleInteractionDoubleClick(row: Int)
    }

    func handleCollectionViewDoubleClick(_ sender: NSClickGestureRecognizer) {
        guard let delegate, let collectionView = delegate.collectionView,
              let indexPath = collectionView.indexPathForItem(at: sender.location(in: collectionView)) else { return }
        delegate.recordInteractionClick(row: indexPath.item)
        delegate.handleInteractionDoubleClick(row: indexPath.item)
    }
}
