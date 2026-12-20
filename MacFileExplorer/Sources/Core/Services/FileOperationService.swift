import Foundation
import Cocoa

/// Unified file operation service providing single-engine copy, move, trash, duplicate,
/// and rename operations with comprehensive conflict resolution, verification,
/// error collection, and UndoManager support.
public enum FileOperationService {

    public struct OperationResult: Sendable {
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

    public enum UndoRecord: Sendable {
        case copy(createdURLs: [URL])
        case move(pairs: [(from: URL, to: URL)])
        case trash(restorations: [(trashedURL: URL, originalURL: URL)])
        case rename(from: URL, to: URL)
        case create(createdURL: URL)
    }

    public struct CopyMoveOptions: Sendable {
        public var autoRenameOnConflict: Bool
        public var allowClone: Bool
        public var maxAutoRenameAttempts: Int

        public init(autoRenameOnConflict: Bool = false, allowClone: Bool = true, maxAutoRenameAttempts: Int = 100) {
            self.autoRenameOnConflict = autoRenameOnConflict
            self.allowClone = allowClone
            self.maxAutoRenameAttempts = maxAutoRenameAttempts
        }
    }

    public typealias ProgressHandler = @Sendable (_ currentFile: String, _ itemsDone: Int, _ totalItems: Int, _ bytesDone: Int64, _ totalBytes: Int64) -> Void

    // MARK: - Same Volume Check

    public static func isSameVolume(_ url1: URL, _ url2: URL) -> Bool {
        let a = try? url1.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
        let b = try? url2.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
        guard let a = a ?? nil, let b = b ?? nil else { return true }
        return a.isEqual(b)
    }

    // MARK: - Copy

    public static func copy(
        items: [URL],
        to destination: URL,
        options: CopyMoveOptions = CopyMoveOptions(),
        progress: ProgressHandler? = nil,
        isCancelled: (@Sendable () -> Bool)? = nil
    ) async -> OperationResult {
        let fileManager = FileManager.default
        var failures: [String] = []
        var processed: [URL] = []
        var createdURLs: [URL] = []
        var bytesProcessed: Int64 = 0

        // Calculate total size if progress handler is provided
        var totalBytes: Int64 = 0
        if progress != nil {
            for item in items {
                if let attrs = try? fileManager.attributesOfItem(atPath: item.path) {
                    let size = (attrs[.size] as? Int64) ?? 0
                    totalBytes += size
                }
            }
        }

        for (index, sourceURL) in items.enumerated() {
            if isCancelled?() == true { break }

            let fileName = sourceURL.lastPathComponent
            var targetURL = destination.appendingPathComponent(fileName)

            // Conflict handling
            if fileManager.fileExists(atPath: targetURL.path) {
                if options.autoRenameOnConflict {
                    let nameWithoutExt = (fileName as NSString).deletingPathExtension
                    let ext = (fileName as NSString).pathExtension
                    var attempt = 1
                    var foundName = false
                    while attempt <= options.maxAutoRenameAttempts {
                        let candidateName = ext.isEmpty ? "\(nameWithoutExt) (\(attempt))" : "\(nameWithoutExt) (\(attempt)).\(ext)"
                        let candidateURL = destination.appendingPathComponent(candidateName)
                        if !fileManager.fileExists(atPath: candidateURL.path) {
                            targetURL = candidateURL
                            foundName = true
                            break
                        }
                        attempt += 1
                    }
                    if !foundName {
                        failures.append("'\(fileName)': Conflict could not be resolved after \(options.maxAutoRenameAttempts) rename attempts.")
                        continue
                    }
                } else {
                    failures.append("'\(fileName)': An item with the same name already exists in '\(destination.lastPathComponent)'.")
                    continue
                }
            }

            var copied = false

            // Try APFS clone first if on same volume
            if options.allowClone && isSameVolume(sourceURL, destination) {
                let cloneStatus = clonefile(sourceURL.path, targetURL.path, 0)
                if cloneStatus == 0 {
                    copied = true
                }
            }

            if !copied {
                do {
                    try fileManager.copyItem(at: sourceURL, to: targetURL)
                    copied = true
                } catch {
                    failures.append("'\(fileName)': \(error.localizedDescription)")
                }
            }

            if copied {
                processed.append(sourceURL)
                createdURLs.append(targetURL)
                let itemSize: Int64 = (try? fileManager.attributesOfItem(atPath: targetURL.path)[.size] as? Int64) ?? 0
                bytesProcessed += itemSize
            }

            progress?(fileName, index + 1, items.count, bytesProcessed, totalBytes)
        }

        let undo: UndoRecord? = createdURLs.isEmpty ? nil : .copy(createdURLs: createdURLs)
        return OperationResult(
            succeeded: failures.isEmpty,
            processedURLs: processed,
            destinationURLs: createdURLs,
            failures: failures,
            undoRecord: undo
        )
    }

    // MARK: - Move

    public static func move(
        items: [URL],
        to destination: URL,
        options: CopyMoveOptions = CopyMoveOptions(),
        progress: ProgressHandler? = nil,
        isCancelled: (@Sendable () -> Bool)? = nil
    ) async -> OperationResult {
        let fileManager = FileManager.default
        var failures: [String] = []
        var processed: [URL] = []
        var movedPairs: [(from: URL, to: URL)] = []

        for (index, sourceURL) in items.enumerated() {
            if isCancelled?() == true { break }

            let fileName = sourceURL.lastPathComponent

            // Moving into the directory where it already lives is a no-op
            if sourceURL.deletingLastPathComponent().standardizedFileURL == destination.standardizedFileURL {
                continue
            }

            var targetURL = destination.appendingPathComponent(fileName)

            // Conflict handling
            if fileManager.fileExists(atPath: targetURL.path) {
                if options.autoRenameOnConflict {
                    let nameWithoutExt = (fileName as NSString).deletingPathExtension
                    let ext = (fileName as NSString).pathExtension
                    var attempt = 1
                    var foundName = false
                    while attempt <= options.maxAutoRenameAttempts {
                        let candidateName = ext.isEmpty ? "\(nameWithoutExt) (\(attempt))" : "\(nameWithoutExt) (\(attempt)).\(ext)"
                        let candidateURL = destination.appendingPathComponent(candidateName)
                        if !fileManager.fileExists(atPath: candidateURL.path) {
                            targetURL = candidateURL
                            foundName = true
                            break
                        }
                        attempt += 1
                    }
                    if !foundName {
                        failures.append("'\(fileName)': Conflict could not be resolved after \(options.maxAutoRenameAttempts) attempts.")
                        continue
                    }
                } else {
                    failures.append("'\(fileName)': An item with the same name already exists in '\(destination.lastPathComponent)'.")
                    continue
                }
            }

            do {
                try fileManager.moveItem(at: sourceURL, to: targetURL)
                processed.append(sourceURL)
                movedPairs.append((from: sourceURL, to: targetURL))
            } catch {
                failures.append("'\(fileName)': \(error.localizedDescription)")
            }

            progress?(fileName, index + 1, items.count, 0, 0)
        }

        let undo: UndoRecord? = movedPairs.isEmpty ? nil : .move(pairs: movedPairs)
        return OperationResult(
            succeeded: failures.isEmpty,
            processedURLs: processed,
            destinationURLs: movedPairs.map { $0.to },
            failures: failures,
            undoRecord: undo
        )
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

    @discardableResult
    public static func undo(_ record: UndoRecord) -> Result<UndoRecord, Error> {
        let fileManager = FileManager.default
        do {
            switch record {
            case .copy(let createdURLs):
                var trashedRestorations: [(trashedURL: URL, originalURL: URL)] = []
                for url in createdURLs {
                    guard fileManager.fileExists(atPath: url.path) else { continue }
                    var resultingURL: NSURL?
                    try fileManager.trashItem(at: url, resultingItemURL: &resultingURL)
                    if let trashed = resultingURL as URL? {
                        trashedRestorations.append((trashedURL: trashed, originalURL: url))
                    }
                }
                return .success(.trash(restorations: trashedRestorations))

            case .create(let createdURL):
                if fileManager.fileExists(atPath: createdURL.path) {
                    var resultingURL: NSURL?
                    try fileManager.trashItem(at: createdURL, resultingItemURL: &resultingURL)
                    if let trashed = resultingURL as URL? {
                        return .success(.trash(restorations: [(trashedURL: trashed, originalURL: createdURL)]))
                    }
                }
                return .success(.copy(createdURLs: [createdURL]))

            case .move(let pairs):
                var reversePairs: [(from: URL, to: URL)] = []
                for pair in pairs {
                    guard fileManager.fileExists(atPath: pair.to.path) else { continue }
                    try fileManager.moveItem(at: pair.to, to: pair.from)
                    reversePairs.append((from: pair.to, to: pair.from))
                }
                return .success(.move(pairs: reversePairs))

            case .trash(let restorations):
                var reTrashedRestorations: [(trashedURL: URL, originalURL: URL)] = []
                for restoration in restorations {
                    guard fileManager.fileExists(atPath: restoration.trashedURL.path) else { continue }
                    var targetURL = restoration.originalURL
                    if fileManager.fileExists(atPath: targetURL.path) {
                        let parent = targetURL.deletingLastPathComponent()
                        let nameWithoutExt = (targetURL.lastPathComponent as NSString).deletingPathExtension
                        let ext = (targetURL.lastPathComponent as NSString).pathExtension
                        var counter = 1
                        repeat {
                            let newName = ext.isEmpty ? "\(nameWithoutExt) (Restored \(counter))" : "\(nameWithoutExt) (Restored \(counter)).\(ext)"
                            targetURL = parent.appendingPathComponent(newName)
                            counter += 1
                        } while fileManager.fileExists(atPath: targetURL.path)
                    }
                    try fileManager.moveItem(at: restoration.trashedURL, to: targetURL)
                    reTrashedRestorations.append((trashedURL: targetURL, originalURL: restoration.originalURL))
                }
                return .success(.trash(restorations: reTrashedRestorations))

            case .rename(let from, let to):
                if fileManager.fileExists(atPath: from.path) {
                    try fileManager.moveItem(at: from, to: to)
                    return .success(.rename(from: to, to: from))
                }
                return .success(.rename(from: to, to: from))
            }
        } catch {
            return .failure(error)
        }
    }
}
