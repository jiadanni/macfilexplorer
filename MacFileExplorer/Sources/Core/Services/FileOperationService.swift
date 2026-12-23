import Foundation
import Cocoa

/// Single-step file operations (create, rename, trash), undo, and the naming and volume
/// helpers shared with `FileOperation`, which performs every copy, move and duplicate.
public enum FileOperationService {

    public struct OperationResult: Sendable {
        public let succeeded: Bool
        public let processedURLs: [URL]
        public let destinationURLs: [URL]
        public let failures: [String]
        public let undoRecord: UndoRecord?
        public var bytesCopied: Int64 = 0

        static let empty = OperationResult(succeeded: true, processedURLs: [], destinationURLs: [], failures: [], undoRecord: nil)
    }

    /// The result of undoing a record: what would redo it, and what could not be reverted.
    public struct UndoOutcome: Sendable {
        public let inverse: UndoRecord?
        public let failures: [String]
    }

    public enum UndoRecord: Sendable {
        case copy(createdURLs: [URL])
        case move(pairs: [(from: URL, to: URL)])
        case trash(restorations: [(trashedURL: URL, originalURL: URL)])
        case rename(from: URL, to: URL)
        case create(createdURL: URL)
    }

    // MARK: - Same Volume Check

    public static func isSameVolume(_ url1: URL, _ url2: URL) -> Bool {
        volumesMatch(url1, url2) ?? true
    }

    /// `nil` when either volume cannot be determined.
    static func volumesMatch(_ url1: URL, _ url2: URL) -> Bool? {
        guard let a = (try? url1.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier,
              let b = (try? url2.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier else { return nil }
        return a.isEqual(b)
    }

    // MARK: - Naming

    enum ConflictNaming {
        case numbered, duplicate, restored

        func name(base: String, attempt: Int) -> String {
            switch self {
            case .numbered: return "\(base) (\(attempt))"
            case .duplicate: return attempt == 1 ? "\(base) copy" : "\(base) copy \(attempt)"
            case .restored: return "\(base) (Restored \(attempt))"
            }
        }
    }

    /// The first free name for `url`, counting broken symlinks as taken.
    static func availableURL(for url: URL, naming: ConflictNaming, alwaysRename: Bool = false, maxAttempts: Int = 10_000) throws -> URL {
        if !alwaysRename, FileOperation.sourceKind(at: url) == .missing { return url }
        let name = url.lastPathComponent as NSString
        let ext = name.pathExtension
        for attempt in 1...max(1, maxAttempts) {
            let base = naming.name(base: name.deletingPathExtension, attempt: attempt)
            let candidate = url.deletingLastPathComponent().appendingPathComponent(ext.isEmpty ? base : "\(base).\(ext)")
            if FileOperation.sourceKind(at: candidate) == .missing { return candidate }
        }
        throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteFileExistsError,
                      userInfo: [NSLocalizedDescriptionKey: "No free name was found after \(maxAttempts) attempts."])
    }

    /// Joins failures for display, keeping an alert readable when many items fail.
    static func summary(of failures: [String], limit: Int = 8) -> String {
        failures.prefix(limit).joined(separator: "\n")
            + (failures.count > limit ? "\n… and \(failures.count - limit) more." : "")
    }

    // MARK: - Create Folder & File

    public static func createFolder(in parentURL: URL, name: String) throws -> (newURL: URL, undoRecord: UndoRecord) {
        let newURL = parentURL.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: newURL.path) {
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteFileExistsError,
                userInfo: [NSLocalizedDescriptionKey: "An item named '\(name)' already exists."]
            )
        }
        try FileManager.default.createDirectory(at: newURL, withIntermediateDirectories: false, attributes: nil)
        return (newURL, .create(createdURL: newURL))
    }

    public static func createFile(in parentURL: URL, name: String, contents: Data = Data()) throws -> (newURL: URL, undoRecord: UndoRecord) {
        let newURL = parentURL.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: newURL.path) {
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteFileExistsError,
                userInfo: [NSLocalizedDescriptionKey: "An item named '\(name)' already exists."]
            )
        }
        guard FileManager.default.createFile(atPath: newURL.path, contents: contents, attributes: nil) else {
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileWriteUnknownError,
                userInfo: [NSLocalizedDescriptionKey: "Failed to create file '\(name)'."]
            )
        }
        return (newURL, .create(createdURL: newURL))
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

    /// Reverts `record` as far as possible. Items are independent, so one that cannot be
    /// reverted is reported and the inverse covers exactly the items that were.
    @discardableResult
    public static func undo(_ record: UndoRecord) -> UndoOutcome {
        let fileManager = FileManager.default
        var failures: [String] = []

        func attempt(_ url: URL, _ work: () throws -> Void) {
            do {
                guard FileOperation.sourceKind(at: url) != .missing else {
                    throw NSError(domain: NSCocoaErrorDomain, code: NSFileNoSuchFileError,
                                  userInfo: [NSLocalizedDescriptionKey: "The item is no longer there."])
                }
                try work()
            } catch {
                logError("Undo failed", detail: "\(url.path): \(error)", to: .fileOperations)
                failures.append("'\(url.lastPathComponent)': \(error.localizedDescription)")
            }
        }

        func trash(_ urls: [URL]) -> UndoRecord? {
            var restorations: [(trashedURL: URL, originalURL: URL)] = []
            for url in urls {
                attempt(url) {
                    var trashed: NSURL?
                    try fileManager.trashItem(at: url, resultingItemURL: &trashed)
                    if let trashed = trashed as URL? { restorations.append((trashedURL: trashed, originalURL: url)) }
                }
            }
            return restorations.isEmpty ? nil : .trash(restorations: restorations)
        }

        let inverse: UndoRecord?
        switch record {
        case .copy(let createdURLs):
            inverse = trash(createdURLs)

        case .create(let createdURL):
            inverse = trash([createdURL])

        case .move(let pairs):
            var reversed: [(from: URL, to: URL)] = []
            for pair in pairs {
                attempt(pair.to) {
                    try fileManager.moveItem(at: pair.to, to: pair.from)
                    reversed.append((from: pair.to, to: pair.from))
                }
            }
            inverse = reversed.isEmpty ? nil : .move(pairs: reversed)

        case .trash(let restorations):
            var restored: [URL] = []
            for restoration in restorations {
                attempt(restoration.trashedURL) {
                    let target = try availableURL(for: restoration.originalURL, naming: .restored)
                    try fileManager.moveItem(at: restoration.trashedURL, to: target)
                    restored.append(target)
                }
            }
            // Redoing a restore means putting the items back in the Trash.
            inverse = restored.isEmpty ? nil : .copy(createdURLs: restored)

        case .rename(let from, let to):
            var renamed = false
            attempt(from) {
                try fileManager.moveItem(at: from, to: to)
                renamed = true
            }
            inverse = renamed ? .rename(from: to, to: from) : nil
        }
        return UndoOutcome(inverse: inverse, failures: failures)
    }
}
