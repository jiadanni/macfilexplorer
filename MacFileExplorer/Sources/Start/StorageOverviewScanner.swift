import Foundation

/// Measures the folders behind each category of the Start page's storage overview.
///
/// Runs synchronously and can take a while: call it from a background task. It stops early
/// when that task is cancelled.
struct StorageOverviewScanner: Sendable {
    struct Category: Sendable {
        let name: String
        let roots: [URL]
        /// Folders inside `roots` that belong to another category.
        var excluded: [URL] = []
    }

    struct CategorySize: Sendable, Equatable {
        let name: String
        let size: Int64
        /// The item limit was reached, so the real size is larger.
        let isEstimate: Bool
    }

    struct Overview: Sendable {
        var volumeName: String
        var totalCapacity: Int64
        var availableCapacity: Int64
        var categories: [CategorySize]
    }

    let categories: [Category]
    /// Most items to visit per category.
    let itemLimit: Int

    init(categories: [Category] = StorageOverviewScanner.standardCategories(), itemLimit: Int = 200_000) {
        self.categories = categories
        self.itemLimit = itemLimit
    }

    static func standardCategories(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Category] {
        let library = home.appendingPathComponent("Library")
        let libraryDeveloper = library.appendingPathComponent("Developer")
        let system = URL(fileURLWithPath: AppConfig.Paths.system)
        return [
            Category(name: "Documents", roots: [home.appendingPathComponent("Documents")]),
            Category(name: "Applications", roots: [URL(fileURLWithPath: AppConfig.Paths.applications), home.appendingPathComponent("Applications")]),
            Category(name: "Developer", roots: [home.appendingPathComponent("Developer"), libraryDeveloper,
                                                home.appendingPathComponent(".npm"), home.appendingPathComponent(".cargo")]),
            Category(name: "System Data", roots: [library], excluded: [libraryDeveloper]),
            // /System/Volumes/Data holds every user file again, under a second path.
            Category(name: "macOS", roots: [system, URL(fileURLWithPath: AppConfig.Paths.library)],
                     excluded: [system.appendingPathComponent("Volumes")])
        ]
    }

    /// Returns nil if the surrounding task was cancelled or the volume cannot be read.
    func run() -> Overview? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let values = try? home.resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
              let sizes = measureCategories() else { return nil }
        return Overview(
            volumeName: values.volumeName ?? "Macintosh HD",
            totalCapacity: Int64(values.volumeTotalCapacity ?? 0),
            availableCapacity: Int64(values.volumeAvailableCapacity ?? 0),
            categories: sizes
        )
    }

    /// Sizes of all categories that are not empty, or nil if the surrounding task was cancelled.
    func measureCategories() -> [CategorySize]? {
        var sizes: [CategorySize] = []
        for category in categories {
            guard let size = measure(category) else { return nil }
            if size.size > 0 { sizes.append(size) }
        }
        return sizes
    }

    private func measure(_ category: Category) -> CategorySize? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        let excluded = Set(category.excluded.map { $0.standardizedFileURL.path })
        var total: Int64 = 0
        var visited = 0

        for root in category.roots {
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys)) else { continue }
            for case let url as URL in enumerator {
                if visited == itemLimit {
                    return CategorySize(name: category.name, size: total, isEstimate: true)
                }
                visited += 1
                if visited.isMultiple(of: 256), Task.isCancelled { return nil }

                if !excluded.isEmpty, excluded.contains(url.standardizedFileURL.path) {
                    enumerator.skipDescendants()
                    continue
                }
                // Directories are not counted themselves, only the files in them.
                guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
                total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            }
        }
        return Task.isCancelled ? nil : CategorySize(name: category.name, size: total, isEstimate: false)
    }
}
