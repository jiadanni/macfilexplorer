import Foundation

// MARK: - FileOperation

protocol FileOperationDelegate: AnyObject {
    func fileOperationDidStart(totalBytes: Int64, fileCount: Int)
    func fileOperationDidProgress(currentFile: String, bytesProcessed: Int64, totalBytes: Int64)
    func fileOperationDidComplete()
    func fileOperationDidFail(error: String)
    func fileOperationDidUpdateQueue(files: [String])
    /// Reported after each top-level item, for operations that finish without streaming bytes.
    func fileOperationDidFinishItem(index: Int, total: Int)
}

extension FileOperationDelegate {
    func fileOperationDidFinishItem(index: Int, total: Int) {}
}

private actor FileOperationControl {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isPaused = false

    func pause() {
        isPaused = true
    }

    func resume() {
        isPaused = false
        resumeAll()
    }

    func cancel() {
        isPaused = false
        resumeAll()
    }

    private func resumeAll() {
        let currentWaiters = waiters
        waiters.removeAll()
        for waiter in currentWaiters {
            waiter.resume()
        }
    }

    func wait() async {
        if !isPaused { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}

/// The one copy and move engine. Dialogs, drops, Duplicate and `FileOperationService` all use it.
///
/// It renames or clones when source and destination share a volume and streams bytes only
/// when it has to. Items are independent: one failure is recorded and the rest continue.
class FileOperation {

    enum OperationType: Sendable {
        case copy
        case move
    }

    /// What to do when an item with the same name already exists at the destination.
    enum ConflictPolicy: Sendable, Equatable {
        case fail
        case rename(maxAttempts: Int)
        /// Finder-style "name copy", used by Duplicate.
        case duplicate
    }

    private struct Transfer {
        let source: URL
        let directory: URL
        let expectedID: FileID?
    }

    let type: OperationType
    var sourceFiles: [URL] { transfers.map(\.source) }
    weak var delegate: FileOperationDelegate?

    private let transfers: [Transfer]
    private let conflictPolicy: ConflictPolicy
    private let control = FileOperationControl()
    private var operationTask: Task<Void, Never>?

    @Atomic private var isPaused = false
    @Atomic private(set) var isCancelled = false
    /// True once the destination root of the item currently being copied exists, so a
    /// failed copy only ever discards what this operation itself created.
    @Atomic private var rootCreated = false
    private var metadataFailed = false
    private var metadataUnsupported = false
    private var lastUpdateTimestamp: CFAbsoluteTime = 0
    private let updateInterval: TimeInterval = 0.1 // 100ms throttle

    /// Overrides the same-volume check so tests can force the chunked cross-volume path.
    var sameVolumeCheckOverride: ((URL, URL) -> Bool)?
    /// Returns an errno (0 for success) in place of copying metadata, for tests.
    var metadataCopyOverride: ((URL, URL) -> Int32)?

    /// What happened. Complete once `waitUntilFinished()` returns, including after a
    /// cancellation or a failure part-way, so finished items can always be undone.
    private(set) var result = FileOperationService.OperationResult.empty

    /// - Parameter expectedIDs: identities captured when the user chose the items. An item
    ///   that has been replaced since then is reported and left alone.
    init(type: OperationType,
         sourceFiles: [URL],
         destination: URL,
         conflictPolicy: ConflictPolicy = .fail,
         expectedIDs: [FileID?] = [],
         delegate: FileOperationDelegate? = nil) {
        self.type = type
        self.conflictPolicy = conflictPolicy
        self.delegate = delegate
        self.transfers = sourceFiles.enumerated().map { index, source in
            Transfer(source: source, directory: destination, expectedID: index < expectedIDs.count ? expectedIDs[index] : nil)
        }
    }

    /// Copies every item next to itself under a "copy" name.
    init(duplicating items: [URL], delegate: FileOperationDelegate? = nil) {
        self.type = .copy
        self.conflictPolicy = .duplicate
        self.delegate = delegate
        self.transfers = items.map {
            Transfer(source: $0, directory: $0.deletingLastPathComponent(), expectedID: Self.itemID(at: $0))
        }
    }

    func start() {
        // A second start() would orphan the running task.
        guard operationTask == nil else { return }
        // Strong capture: the engine must outlive its view until the disk is consistent.
        let task = Task.detached(priority: .userInitiated) { [self] in
            await performOperation()
        }
        operationTask = task
        let token = ActiveFileOperations.shared.begin(
            .init(cancel: { [weak self] in self?.cancel() }, waitUntilFinished: { await task.value })
        )
        Task.detached {
            await task.value
            ActiveFileOperations.shared.end(token)
        }
    }

    /// Starts the operation and returns its result once it has finished or been cancelled.
    func run() async -> FileOperationService.OperationResult {
        start()
        await waitUntilFinished()
        return result
    }

    func pause() {
        isPaused = true
        Task { await control.pause() }
    }

    func resume() {
        isPaused = false
        Task { await control.resume() }
    }

    func cancel() {
        isCancelled = true
        operationTask?.cancel()
        Task { await control.cancel() }
    }

    func waitUntilFinished() async {
        await operationTask?.value
    }

    private var shouldStop: Bool { Task.isCancelled || isCancelled }

    // MARK: - Running

    private func performOperation() async {
        var outcome = Outcome()
        defer { result = outcome.result(for: type) }

        // Only items that must be streamed are measured. Renames and clones take the same
        // time whatever the size, so walking their contents first would be the slow part.
        var totalSize: Int64 = 0
        var queue: [String] = []
        for transfer in transfers {
            if shouldStop { return }
            if isOnSameVolume(transfer.source, transfer.directory) {
                queue.append(transfer.source.lastPathComponent)
            } else {
                totalSize += await measure(transfer.source, queue: &queue)
            }
        }
        if shouldStop { return }

        delegate?.fileOperationDidStart(totalBytes: totalSize, fileCount: queue.count)
        let displayLimit = 500 // a longer list would freeze the text view
        var shown = Array(queue.prefix(displayLimit))
        if queue.count > displayLimit {
            shown.append("... and \(queue.count - displayLimit) more items")
        }
        delegate?.fileOperationDidUpdateQueue(files: shown)

        for (index, transfer) in transfers.enumerated() {
            if shouldStop { return }
            if isPaused { await control.wait() }
            if shouldStop { return }

            do {
                try await process(transfer, totalSize: &totalSize, outcome: &outcome)
            } catch is CancellationError {
                return
            } catch {
                logError("File operation failed", detail: "\(transfer.source.path): \(error)", to: .fileOperations)
                outcome.failures.append("'\(transfer.source.lastPathComponent)': \(error.localizedDescription)")
            }
            delegate?.fileOperationDidFinishItem(index: index + 1, total: transfers.count)
        }

        delegate?.fileOperationDidProgress(currentFile: "", bytesProcessed: outcome.bytes, totalBytes: totalSize)
        // Publish before notifying: the delegate reads the undo record from the result.
        result = outcome.result(for: type)
        if outcome.failures.isEmpty {
            delegate?.fileOperationDidComplete()
        } else {
            delegate?.fileOperationDidFail(error: FileOperationService.summary(of: outcome.failures))
        }
    }

    private struct Outcome {
        var pairs: [(from: URL, to: URL)] = []
        var failures: [String] = []
        /// Extra copies left behind by a move that kept its original.
        var copies: [URL] = []
        var bytes: Int64 = 0

        func result(for type: OperationType) -> FileOperationService.OperationResult {
            var undo: FileOperationService.UndoRecord?
            switch type {
            case .copy where !pairs.isEmpty: undo = .copy(createdURLs: pairs.map(\.to))
            case .move where !pairs.isEmpty: undo = .move(pairs: pairs)
            default: break
            }
            return FileOperationService.OperationResult(
                succeeded: failures.isEmpty,
                processedURLs: pairs.map(\.from),
                destinationURLs: pairs.map(\.to) + copies,
                failures: failures,
                undoRecord: undo,
                bytesCopied: bytes
            )
        }
    }

    private func process(_ transfer: Transfer, totalSize: inout Int64, outcome: inout Outcome) async throws {
        let source = transfer.source
        // Moving an item into the folder it already lives in is a no-op, not a rename.
        if type == .move, Self.isSameDirectory(source.deletingLastPathComponent(), transfer.directory) { return }

        if let expected = transfer.expectedID, Self.itemID(at: source) != expected {
            throw Self.posixError(ESTALE, "The item changed after it was selected, so it was left alone")
        }

        let target = try resolveTarget(for: transfer)
        let sameVolume = isOnSameVolume(source, transfer.directory)

        if sameVolume {
            if type == .move {
                try FileManager.default.moveItem(at: source, to: target)
                outcome.pairs.append((from: source, to: target))
                return
            }
            if clonefile(source.path, target.path, UInt32(CLONE_NOFOLLOW)) == 0 {
                outcome.pairs.append((from: source, to: target))
                return
            }
            // Not a cloning file system: stream it, now that its size matters.
            var ignored: [String] = []
            totalSize += await measure(source, queue: &ignored)
        }

        rootCreated = false
        metadataFailed = false
        metadataUnsupported = false
        do {
            try await processRecursively(at: source, to: target, totalSize: totalSize, bytesProcessed: &outcome.bytes, isRoot: true)
        } catch {
            // Discard only what this operation created; the source has not been touched.
            if rootCreated { try? FileManager.default.removeItem(at: target) }
            throw error
        }

        guard type == .move else {
            outcome.pairs.append((from: source, to: target))
            return
        }
        if metadataFailed {
            outcome.copies.append(target)
            outcome.failures.append("'\(source.lastPathComponent)': copied, but the original was kept because its tags or permissions could not be copied.")
            return
        }
        do {
            try FileManager.default.removeItem(at: source)
        } catch {
            outcome.copies.append(target)
            throw error
        }
        outcome.pairs.append((from: source, to: target))
        if metadataUnsupported {
            outcome.failures.append("'\(source.lastPathComponent)': moved, but the destination disk cannot store all of its tags or permissions.")
        }
    }

    private func resolveTarget(for transfer: Transfer) throws -> URL {
        let target = transfer.directory.appendingPathComponent(transfer.source.lastPathComponent)
        switch conflictPolicy {
        case .duplicate:
            return try FileOperationService.availableURL(for: target, naming: .duplicate, alwaysRename: true)
        case .rename(let maxAttempts):
            return try FileOperationService.availableURL(for: target, naming: .numbered, maxAttempts: maxAttempts)
        case .fail:
            guard Self.sourceKind(at: target) == .missing else {
                throw Self.posixError(EEXIST, "An item with the same name already exists in '\(transfer.directory.lastPathComponent)'")
            }
            return target
        }
    }

    /// Total size of the regular files in `url`, adding their names to `queue`.
    private func measure(_ url: URL, queue: inout [String]) async -> Int64 {
        guard Self.sourceKind(at: url) == .directory,
              let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey]) else {
            queue.append(url.lastPathComponent)
            return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        var size: Int64 = 0
        var visited = 0
        while let child = enumerator.nextObject() as? URL {
            if shouldStop { return size }
            if isPaused { await control.wait() }
            queue.append(child.lastPathComponent)
            if let values = try? child.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]), values.isDirectory != true {
                size += Int64(values.fileSize ?? 0)
            }
            visited += 1
            if visited % 100 == 0 { await Task.yield() }
        }
        return size
    }

    private func sendProgress(currentFile: String, bytesProcessed: Int64, totalBytes: Int64) {
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastUpdateTimestamp >= updateInterval || bytesProcessed == totalBytes {
            lastUpdateTimestamp = now
            delegate?.fileOperationDidProgress(currentFile: currentFile, bytesProcessed: bytesProcessed, totalBytes: totalBytes)
        }
    }

    private func isOnSameVolume(_ url1: URL, _ url2: URL) -> Bool {
        if let override = sameVolumeCheckOverride { return override(url1, url2) }
        // Unknown means "stream it": slower, but always correct.
        return FileOperationService.volumesMatch(url1, url2) ?? false
    }

    // MARK: - Copy primitives

    enum SourceKind: Equatable {
        case regular, directory, symlink, other, missing
    }

    /// Classifies an item *without* following symlinks, so links are copied as links
    /// (never dereferenced) and broken links are not mistaken for missing files.
    static func sourceKind(at url: URL) -> SourceKind {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return .missing }
        switch info.st_mode & S_IFMT {
        case S_IFREG: return .regular
        case S_IFDIR: return .directory
        case S_IFLNK: return .symlink
        default: return .other
        }
    }

    static func containsSpecialItems(at url: URL) -> Bool {
        if sourceKind(at: url) == .other { return true }
        guard sourceKind(at: url) == .directory else { return false }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { return false }
        while let fileURL = enumerator.nextObject() as? URL {
            if sourceKind(at: fileURL) == .other {
                return true
            }
        }
        return false
    }

    static func isSameDirectory(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.resolvingSymlinksInPath().standardizedFileURL.path == rhs.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func posixError(_ code: Int32, _ context: String) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code),
                userInfo: [NSLocalizedDescriptionKey: "\(context): \(String(cString: strerror(code)))"])
    }

    /// Identity of the item itself, without following a final symlink.
    static func itemID(at url: URL) -> FileID? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return FileID(dev: UInt64(info.st_dev), ino: UInt64(info.st_ino))
    }

    /// Copies permissions, ownership (best effort), timestamps, ACLs and extended
    /// attributes (including `com.apple.quarantine` and Finder tags). A failure does not
    /// stop a copy, but it is remembered: a move must not discard the only good original.
    private func copyMetadata(from source: URL, to destination: URL) {
        let flags = copyfile_flags_t(COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_ACL | COPYFILE_NOFOLLOW_SRC | COPYFILE_NOFOLLOW_DST)
        let status = metadataCopyOverride?(source, destination) ?? (copyfile(source.path, destination.path, nil, flags) == 0 ? 0 : errno)
        guard status != 0 else { return }
        logError("Copying file metadata failed", detail: "\(destination.path): \(String(cString: strerror(status)))", to: .fileOperations)
        if status == ENOTSUP {
            metadataUnsupported = true
        } else {
            metadataFailed = true
        }
    }

    private func processRecursively(at source: URL, to destination: URL, totalSize: Int64, bytesProcessed: inout Int64, isRoot: Bool = false) async throws {
        let fileManager = FileManager.default

        switch Self.sourceKind(at: source) {
        case .missing:
            throw Self.posixError(ENOENT, "'\(source.lastPathComponent)' disappeared during the operation")

        case .other:
            throw Self.posixError(ENOTSUP, "'\(source.lastPathComponent)' is a device, socket or pipe and cannot be copied")

        case .symlink:
            let target = try fileManager.destinationOfSymbolicLink(atPath: source.path)
            try fileManager.createSymbolicLink(atPath: destination.path, withDestinationPath: target)
            if isRoot { rootCreated = true }
            copyMetadata(from: source, to: destination)

        case .directory:
            // Created private (0700) and given the source's real permissions only after
            // its contents are in place, so nothing is readable early.
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
            if isRoot { rootCreated = true }
            let contents = try fileManager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            for item in contents {
                if Task.isCancelled || isCancelled { throw CancellationError() }
                if isPaused {
                    await control.wait()
                }

                let itemDestination = destination.appendingPathComponent(item.lastPathComponent)
                try await processRecursively(at: item, to: itemDestination, totalSize: totalSize, bytesProcessed: &bytesProcessed)
            }
            copyMetadata(from: source, to: destination)

        case .regular:
            try await chunkedCopy(from: source, to: destination, totalSize: totalSize, bytesProcessed: &bytesProcessed, isRoot: isRoot)
        }
    }

    private func chunkedCopy(from source: URL, to destination: URL, totalSize: Int64, bytesProcessed: inout Int64, isRoot: Bool) async throws {
        let fileManager = FileManager.default
        let fileName = source.lastPathComponent

        let inputFD = open(source.path, O_RDONLY | O_NOFOLLOW)
        guard inputFD >= 0 else { throw Self.posixError(errno, "Failed to open '\(fileName)' for reading") }
        defer { close(inputFD) }

        // O_EXCL: never truncate or write through something that appeared since the
        // conflict check. Created 0600 and fixed up by copyMetadata once complete.
        let outputFD = open(destination.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard outputFD >= 0 else { throw Self.posixError(errno, "Failed to create '\(fileName)' at the destination") }
        if isRoot { rootCreated = true }
        var outputClosed = false
        defer { if !outputClosed { close(outputFD) } }

        let bufferSize = 1024 * 1024 // 1MB buffer
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        var chunkCount = 0
        while true {
            if Task.isCancelled || isCancelled {
                try? fileManager.removeItem(at: destination) // Cleanup partial file
                throw CancellationError()
            }
            if isPaused {
                await control.wait()
            }

            let bytesRead = read(inputFD, buffer, bufferSize)
            if bytesRead < 0 {
                if errno == EINTR { continue }
                throw Self.posixError(errno, "Failed to read '\(fileName)'")
            }
            if bytesRead == 0 { break }

            var written = 0
            while written < bytesRead {
                let n = write(outputFD, buffer.advanced(by: written), bytesRead - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw Self.posixError(errno, "Failed to write '\(fileName)'")
                }
                if n == 0 { throw Self.posixError(EIO, "Failed to write '\(fileName)'") }
                written += n
            }

            bytesProcessed += Int64(bytesRead)
            sendProgress(currentFile: fileName, bytesProcessed: bytesProcessed, totalBytes: totalSize)

            chunkCount += 1
            if chunkCount % 8 == 0 {
                await Task.yield()
            }
        }

        if close(outputFD) != 0 {
            outputClosed = true
            throw Self.posixError(errno, "Failed to finish writing '\(fileName)'")
        }
        outputClosed = true

        copyMetadata(from: source, to: destination)
    }
}
