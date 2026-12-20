import Cocoa

/// Encapsulates selection-related helpers for the file browser so the view controller
/// can delegate common selection logic.
final class FileBrowserSelectionManager {
    func currentSingleSelection(outlineView: NSOutlineView) -> FileItem? {
        let selected = outlineView.selectedRowIndexes
        guard selected.count == 1, let row = selected.first else { return nil }
        return outlineView.item(atRow: row) as? FileItem
    }

    struct SelectionContext {
        let outlineView: NSOutlineView?
        let collectionView: NSCollectionView?
        let browserView: NSBrowser?
        let fileItemForColumn: ((Int) -> FileItem?)?
        let viewMode: ViewMode
        let rootItem: FileItem?
    }

    func selectedItems(in context: SelectionContext) -> [FileItem] {
        switch context.viewMode {
        case .list:
            guard let outlineView = context.outlineView else { return [] }
            return outlineView.selectedRowIndexes.compactMap { idx in
                outlineView.item(atRow: idx) as? FileItem
            }
        case .icons, .windowsList:
            guard let collectionView = context.collectionView, let children = context.rootItem?.children else { return [] }
            return collectionView.selectionIndexes.compactMap { index in
                guard index >= 0, index < children.count else { return nil }
                return children[index]
            }
        case .columns:
            guard
                let browserView = context.browserView,
                let resolver = context.fileItemForColumn
            else { return [] }

            let selectedColumn = browserView.selectedColumn
            guard selectedColumn >= 0 else { return [] }

            var items: [FileItem] = []
            if let selectedRows = browserView.selectedRowIndexes(inColumn: selectedColumn) {
                selectedRows.forEach { row in
                    if let parent = resolver(selectedColumn),
                       let children = parent.children,
                       row >= 0, row < children.count {
                        items.append(children[row])
                    }
                }
            }
            return items

        }
    }
}
