//
//  StorageItem.swift
//  MacFileExplorer
//
//  Data model for storage analysis with hierarchical size calculations
//

import Foundation

/// Represents a file or folder in the storage analysis tree
class StorageItem {
    private var _fileItem: FileItem?
    var fileItem: FileItem {
        if let item = _fileItem { return item }
        let item = FileItem(url: url)
        _fileItem = item
        return item
    }
    let url: URL
    let name: String
    let isDirectory: Bool

    /// Size of this item only (file size, or 0 for directories)
    private(set) var ownSize: Int64

    /// Total size including all children (for directories)
    private(set) var totalSize: Int64

    /// Number of files contained (0 for files, count for directories)
    private(set) var fileCount: Int

    /// Number of subdirectories (0 for files, count for directories)
    private(set) var folderCount: Int

    /// Percentage of parent's total size (0-100)
    var percentage: Double = 0.0

    /// File category for visualization
    let category: StorageCategory

    /// Child items (only populated for directories)
    var children: [StorageItem] = []

    /// Parent item (nil for root)
    weak var parent: StorageItem?

    /// Modification date
    let modificationDate: Date?

    /// Whether this item was scanned (children loaded)
    var isScanned: Bool = false

    init(fileItem: FileItem) {
        self._fileItem = fileItem
        self.url = fileItem.url
        self.name = fileItem.name
        self.isDirectory = fileItem.isDirectory
        self.ownSize = fileItem.isDirectory ? 0 : fileItem.size
        self.totalSize = self.ownSize
        self.fileCount = fileItem.isDirectory ? 0 : 1
        self.folderCount = 0
        self.category = StorageCategory.categorize(fileItem: fileItem)
        self.modificationDate = fileItem.modificationDate
    }

    /// Fast, lightweight initializer using prefetched URLResourceValues.
    init(url: URL, resourceValues: URLResourceValues) {
        self._fileItem = nil
        self.url = url
        self.name = url.lastPathComponent
        let isDir = resourceValues.isDirectory ?? false
        self.isDirectory = isDir
        let allocated = resourceValues.totalFileAllocatedSize ?? resourceValues.fileAllocatedSize ?? resourceValues.fileSize ?? 0
        let size = isDir ? 0 : Int64(allocated)
        self.ownSize = size
        self.totalSize = size
        self.fileCount = isDir ? 0 : 1
        self.folderCount = 0
        self.category = StorageCategory.categorize(url: url, isDirectory: isDir)
        self.modificationDate = resourceValues.contentModificationDate
    }

    /// Convenience initializer for direct URL
    convenience init(url: URL) throws {
        let fileItem = FileItem(url: url)
        self.init(fileItem: fileItem)
    }

    /// Adds a child item and updates size calculations
    func addChild(_ child: StorageItem) {
        children.append(child)
        child.parent = self
        updateSizeFromChild(child)
    }

    /// Bytes counted in `totalSize` whose items were not kept in `children`, by category,
    /// so the category breakdown still adds up to the total.
    private var unretainedSizes: [StorageCategory: Int64] = [:]

    /// Counts a child in the totals without keeping it in the tree (e.g. below the size threshold).
    func addUnretainedChild(_ child: StorageItem) {
        unretainedSizes.merge(child.categoryBreakdown(), uniquingKeysWith: +)
        addToTotals(size: child.totalSize, fileCount: child.fileCount, folderCount: (child.isDirectory ? 1 : 0) + child.folderCount)
    }

    private func addToTotals(size: Int64, fileCount: Int, folderCount: Int) {
        totalSize += size
        self.fileCount += fileCount
        self.folderCount += folderCount
        parent?.addToTotals(size: size, fileCount: fileCount, folderCount: folderCount)
    }

    /// Updates this item's total size based on a child's size
    private func updateSizeFromChild(_ child: StorageItem) {
        totalSize += child.totalSize
        fileCount += child.fileCount
        folderCount += (child.isDirectory ? 1 : 0) + child.folderCount

        // Update percentage for the child
        if totalSize > 0 {
            child.percentage = (Double(child.totalSize) / Double(totalSize)) * 100.0
        }

        // Propagate up the tree
        parent?.updateSizeFromChild(child)
    }

    /// Recalculates percentages for all children
    func recalculatePercentages() {
        guard totalSize > 0 else { return }

        for child in children {
            child.percentage = (Double(child.totalSize) / Double(totalSize)) * 100.0
            child.recalculatePercentages()
        }
    }

    /// Sorts children by size (descending)
    func sortChildrenBySize() {
        children.sort { $0.totalSize > $1.totalSize }
        for child in children {
            child.sortChildrenBySize()
        }
    }

    /// Formatted size string
    var formattedSize: String {
        return ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
    }

    /// Formatted percentage string
    var formattedPercentage: String {
        return String(format: "%.1f%%", percentage)
    }

    /// Returns items by category breakdown
    func categoryBreakdown() -> [StorageCategory: Int64] {
        var breakdown: [StorageCategory: Int64] = [:]

        func traverse(_ item: StorageItem) {
            if !item.isDirectory || (item.children.isEmpty && item.unretainedSizes.isEmpty) {
                // Leaf node - count its size toward its category
                breakdown[item.category, default: 0] += item.totalSize
            } else {
                // Directory - its small files, then the retained children
                breakdown.merge(item.unretainedSizes, uniquingKeysWith: +)
                for child in item.children {
                    traverse(child)
                }
            }
        }

        traverse(self)
        return breakdown
    }

    /// Debug description
    var debugDescription: String {
        return "\(name): \(formattedSize) (\(formattedPercentage)), \(fileCount) files, \(folderCount) folders"
    }
}

// MARK: - Hashable & Equatable
extension StorageItem: Hashable {
    static func == (lhs: StorageItem, rhs: StorageItem) -> Bool {
        return lhs.url == rhs.url
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(url)
    }
}

// MARK: - Comparable (for sorting)
extension StorageItem: Comparable {
    static func < (lhs: StorageItem, rhs: StorageItem) -> Bool {
        return lhs.totalSize < rhs.totalSize
    }
}
