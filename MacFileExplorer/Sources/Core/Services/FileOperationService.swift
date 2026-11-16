import Foundation

/// Unified file operation service providing single-engine copy, move, trash, duplicate,
/// and rename operations with comprehensive conflict resolution, verification,
/// error collection, and UndoManager support.
public enum FileOperationService {

    public struct OperationResult {
        public let succeeded: Bool
        public let processedURLs: [URL]
        public let destinationURLs: [URL]
        public let failures: [String]
        public let undoRecord: UndoRecord?

        public init(succeeded: Bool, processedURLs: [URL], destinationURLs: [URL], failures: [String], undoRecord: UndoRecord?) {
            self.succeeded = succeeded
            self.processedURLs = processedURLs
            self.destinationURLs = destinationURLs
            self.failures = failures
            self.undoRecord = undoRecord
        }
    }

    public enum UndoRecord {
        case copy(createdURLs: [URL])
        case move(pairs: [(from: URL, to: URL)])
        case trash(restorations: [(trashedURL: URL, originalURL: URL)])
        case rename(from: URL, to: URL)
    }

    // MARK: - Trash

    @discardableResult
    public static func moveToTrash(items: [URL]) -> OperationResult {
        let fileManager = FileManager.default
        var failures: [String] = []
        var processed: [URL] = []
        var restorations: [(trashedURL: URL, originalURL: URL)] = []

        for url in items {
            do {
                var resultingURL: NSURL?
                try fileManager.trashItem(at: url, resultingItemURL: &resultingURL)
                processed.append(url)
                if let trashed = resultingURL as URL? {
                    restorations.append((trashedURL: trashed, originalURL: url))
                }
            } catch {
                failures.append("'\(url.lastPathComponent)': \(error.localizedDescription)")
            }
        }

        let undo: UndoRecord? = restorations.isEmpty ? nil : .trash(restorations: restorations)
        return OperationResult(
            succeeded: failures.isEmpty,
            processedURLs: processed,
            destinationURLs: restorations.map { $0.trashedURL },
            failures: failures,
            undoRecord: undo
        )
    }

    // MARK: - Duplicate

    public static func duplicate(url: URL) throws -> (newURL: URL, undoRecord: UndoRecord) {
        let fileManager = FileManager.default
        let parentURL = url.deletingLastPathComponent()
        let originalName = url.lastPathComponent
        let ext = (originalName as NSString).pathExtension
        let nameWithoutExt = (originalName as NSString).deletingPathExtension

        var counter = 1
        var newURL: URL
        repeat {
            let newName = "\(nameWithoutExt) copy\(counter > 1 ? " \(counter)" : "")\(!ext.isEmpty ? ".\(ext)" : "")"
            newURL = parentURL.appendingPathComponent(newName)
            counter += 1
        } while fileManager.fileExists(atPath: newURL.path)

        // Try clonefile first for instantaneous APFS duplicate
        let cloneResult = clonefile(url.path, newURL.path, 0)
        if cloneResult != 0 {
            try fileManager.copyItem(at: url, to: newURL)
        }

        return (newURL, .copy(createdURLs: [newURL]))
    }

    // MARK: - Rename

    public static func rename(item: URL, to newName: String) throws -> (newURL: URL, undoRecord: UndoRecord) {
        guard newName != item.lastPathComponent else {
            return (item, .rename(from: item, to: item))
        }

        let destination = item.deletingLastPathComponent().appendingPathComponent(newName)

        let isSameFile: Bool = {
            guard let a = FileSystemHelpers.fileID(for: item), let b = FileSystemHelpers.fileID(for: destination) else { return false }
            return a == b
        }()

        if FileOperation.sourceKind(at: destination) != .missing && !isSameFile {
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteFileExistsError,
                userInfo: [NSLocalizedDescriptionKey: "An item named '\(newName)' already exists in this folder."]
            )
        }

        try FileManager.default.moveItem(at: item, to: destination)
        return (destination, .rename(from: destination, to: item))
    }

    // MARK: - Undo Execution

    public static func undo(_ record: UndoRecord) {
        let fileManager = FileManager.default
        switch record {
        case .copy(let createdURLs):
            for url in createdURLs {
                try? fileManager.trashItem(at: url, resultingItemURL: nil)
            }
        case .move(let pairs):
            for pair in pairs {
                try? fileManager.moveItem(at: pair.to, to: pair.from)
            }
        case .trash(let restorations):
            for restoration in restorations {
                try? fileManager.moveItem(at: restoration.trashedURL, to: restoration.originalURL)
            }
        case .rename(let from, let to):
            try? fileManager.moveItem(at: from, to: to)
        }
    }
}
