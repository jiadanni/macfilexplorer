import Cocoa

protocol FileOperationsManagerDelegate: AnyObject {
    func fileOperationsManager(_ manager: FileOperationsManager, didRequestPresentSheet viewController: NSViewController)
    func fileOperationsManager(_ manager: FileOperationsManager, didRequestPresentError message: String)
    func fileOperationsManagerDidRequestRefresh(_ manager: FileOperationsManager)
    func fileOperationsManagerDidRequestRefreshSource(_ manager: FileOperationsManager, sourcePane: FileBrowserViewController)
    var window: NSWindow? { get }
}

@MainActor
final class FileOperationsManager {
    weak var delegate: FileOperationsManagerDelegate?
    private let settings: SettingsStoreProtocol
    /// Copy/move dialogs are presented as sheets, which retain only the window,
    /// so the controller (and the FileOperation it owns) must be kept alive here.
    private var activeDialogs: [ObjectIdentifier: FileCopyMoveDialog] = [:]
    
    init(delegate: FileOperationsManagerDelegate?, settings: SettingsStoreProtocol = SettingsStore.shared) {
        self.delegate = delegate
        self.settings = settings
    }

    // MARK: - Validation

    /// Pure path-containment check; no actor state touched, safe to call from anywhere.
    nonisolated public static func isValidDestination(_ destination: URL, for urls: [URL]) -> Bool {
        // Resolve symlinks and standardize to prevent traversal bypasses
        let resolvedDest = destination.resolvingSymlinksInPath().standardizedFileURL

        for source in urls {
            let resolvedSource = source.resolvingSymlinksInPath().standardizedFileURL

            // Check for exact match (using standardized and resolved paths)
            if resolvedSource == resolvedDest || source.standardizedFileURL == destination.standardizedFileURL {
                return false
            }

            // Check if destination is inside source (prevent moving folder into itself)
            // 1. FileID-based ancestor check (robust against symlinks and path aliasing)
            if FileSystemHelpers.isAncestorByFileID(ancestor: resolvedSource, descendant: resolvedDest) {
                return false
            }
            if FileSystemHelpers.isAncestorByFileID(ancestor: source.standardizedFileURL, descendant: destination.standardizedFileURL) {
                return false
            }

            // 2. Fallback path string prefix check (e.g. if one of the paths doesn't exist yet on disk)
            let sourceString = resolvedSource.path
            let destString = resolvedDest.path
            if destString.hasPrefix(sourceString + "/") {
                return false
            }
            let rawSourceString = source.standardizedFileURL.path
            let rawDestString = destination.standardizedFileURL.path
            if rawDestString.hasPrefix(rawSourceString + "/") {
                return false
            }
        }

        return true
    }

    nonisolated public func isValidDestination(_ destination: URL, for urls: [URL]) -> Bool {
        Self.isValidDestination(destination, for: urls)
    }
    
    nonisolated static func isDirectChild(_ item: URL, of directory: URL) -> Bool {
        let parent = item.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let dir = directory.resolvingSymlinksInPath().standardizedFileURL
        return parent.path == dir.path
    }

    /// For a move, removes items that already live in `destination` (moving them is a no-op).
    nonisolated static func droppingNoOpMoves(_ items: [URL], operation: FileOperationType, destination: URL?) -> [URL] {
        guard operation == .move, let target = destination else { return items }
        return items.filter { !FileOperation.isSameDirectory($0.deletingLastPathComponent(), target) }
    }

    // MARK: - Drag & Drop Helpers
    
    func preferredDragOperation(from info: NSDraggingInfo, modifierFlags: NSEvent.ModifierFlags? = nil) -> FileOperationType? {
        let osModifierFlags = modifierFlags ?? NSApp.currentEvent?.modifierFlags ?? []
        let sourceMask = info.draggingSourceOperationMask

        if osModifierFlags.contains(.option), sourceMask.contains(.copy) {
            return .copy
        }
        if sourceMask.contains(.move) {
            return .move
        }
        if sourceMask.contains(.copy) {
            return .copy
        }
        return nil
    }

    // MARK: - Operations

    func perform(_ operation: FileOperationType, items: [URL], destination: URL?, sourcePane: FileBrowserViewController? = nil, currentDirectory: URL) {
        // Resolve once so the confirm and no-confirm paths see the same destination;
        // nil means "the current directory" (e.g. paste).
        let destination: URL? = operation == .delete ? destination : (destination ?? currentDirectory)

        // Moving an item into the folder it already lives in is a no-op, not a rename.
        let items = Self.droppingNoOpMoves(items, operation: operation, destination: destination)
        guard !items.isEmpty else { return }

        // Capture file identities now, at selection time, so the check at execution time
        // spans any confirmation dialog rather than a few instructions.
        let expectedIDs = items.map { FileSystemHelpers.fileID(for: $0) }

        if operation != .delete, let resolvedDestination = destination {
            guard isValidDestination(resolvedDestination, for: items) else {
                delegate?.fileOperationsManager(self, didRequestPresentError: "Can't move or copy an item into itself or one of its subfolders.")
                return
            }
        }

        // If confirmation is enabled, show the dialog first
        let confirmOps: Bool
        switch operation {
        case .copy:
            confirmOps = settings.confirmCopyOperations
        case .move:
            confirmOps = settings.confirmMoveOperations
        case .delete:
            confirmOps = settings.confirmDeleteOperations
        }
        
        if confirmOps {
            if operation == .delete {
                Task { @MainActor in
                    let alert = NSAlert()
                    alert.messageText = "Delete \(items.count) item(s)?"
                    alert.informativeText = "Are you sure you want to move \(items.count) item(s) to the Trash? This action can be undone from the Trash."
                    alert.addButton(withTitle: "Delete")
                    alert.addButton(withTitle: "Cancel")
                    alert.alertStyle = .warning
                    
                    let response: NSApplication.ModalResponse
                    if let window = self.delegate?.window {
                        response = await alert.beginSheetModal(for: window)
                    } else {
                        response = alert.runModal()
                    }
                    
                    if response == .alertFirstButtonReturn {
                        // Proceed with delete
                        // Note: Auto-rename is irrelevant for delete (uses Trash)
                        self.execute(ExecutionRequest(operation: operation, items: items, destination: destination, sourcePane: sourcePane, autoRename: false, expectedIDs: expectedIDs))
                    }
                }
            } else {
                let opType: FileCopyMoveDialog.OperationType = (operation == .copy) ? .copy : .move
                let confirmationDialog = FileCopyMoveDialog(operationType: opType, sourceFiles: items, destination: destination ?? currentDirectory)
                
                let dialogID = ObjectIdentifier(confirmationDialog)
                activeDialogs[dialogID] = confirmationDialog
                confirmationDialog.onClose = { [weak self] in
                    self?.activeDialogs[dialogID] = nil
                }

                confirmationDialog.onCompletion = { [weak self] in
                    guard let self else { return }
                    if let undo = confirmationDialog.operation?.lastUndoRecord, let undoManager = self.delegate?.window?.undoManager {
                        undoManager.registerUndo(withTarget: undoManager) { _ in
                            FileOperationService.undo(undo)
                        }
                        undoManager.setActionName(opType == .copy ? "Copy" : "Move")
                    }
                    self.delegate?.fileOperationsManagerDidRequestRefresh(self)
                    if operation == .move, let sourcePane {
                        self.delegate?.fileOperationsManagerDidRequestRefreshSource(self, sourcePane: sourcePane)
                    }
                }
                
                if let hostWindow = delegate?.window, let sheet = confirmationDialog.window {
                    hostWindow.beginSheet(sheet, completionHandler: nil)
                } else {
                    // Fallback if no window available (shouldn't happen in normal flow)
                    confirmationDialog.showWindow(nil)
                }
            }
        } else {
            // Execute immediately without confirmation
            // NOTE: Auto-rename defaults to setting if skipping dialog
            let autoRename = settings.autoRenameOnConflict
            execute(ExecutionRequest(operation: operation, items: items, destination: destination, sourcePane: sourcePane, autoRename: autoRename, expectedIDs: expectedIDs))
        }
    }

    private struct ExecutionRequest {
        let operation: FileOperationType
        let items: [URL]
        let destination: URL?
        let sourcePane: FileBrowserViewController?
        let autoRename: Bool
        let expectedIDs: [FileID?]
    }

    private func execute(_ request: ExecutionRequest) {
        let operation = request.operation
        let items = request.items
        let destination = request.destination
        let sourcePane = request.sourcePane
        let autoRename = request.autoRename
        let expectedIDs = request.expectedIDs
        let showProgress = settings.showOperationProgress
        let progressVC = showProgress ? ProgressViewController() : nil
        
        if let progressVC = progressVC {
            delegate?.fileOperationsManager(self, didRequestPresentSheet: progressVC)
        }
        
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            ProcessInfo.processInfo.disableSuddenTermination()
            defer {
                ProcessInfo.processInfo.enableSuddenTermination()
            }
            let startTime = Date()
            let options = FileOperationService.CopyMoveOptions(
                autoRenameOnConflict: autoRename,
                allowClone: true,
                maxAutoRenameAttempts: AppConfig.Limits.maxAutoRenameAttempts
            )

            let result: FileOperationService.OperationResult
            switch operation {
            case .delete:
                var validItems: [URL] = []
                for (index, sourceURL) in items.enumerated() {
                    let sourceFileID = index < expectedIDs.count ? expectedIDs[index] : nil
                    if let expectedID = sourceFileID, !FileSystemHelpers.validateFileID(expectedID, for: sourceURL) {
                        await MainActor.run {
                            self.delegate?.fileOperationsManager(self, didRequestPresentError: "File was modified before deletion: \(sourceURL.lastPathComponent)")
                        }
                        continue
                    }
                    validItems.append(sourceURL)
                }
                result = FileOperationService.moveToTrash(items: validItems)

            case .copy:
                let dest = destination ?? FileManager.default.temporaryDirectory
                result = await FileOperationService.copy(
                    items: items,
                    to: dest,
                    options: options,
                    progress: { currentFile, done, total, _, _ in
                        Task { @MainActor in
                            progressVC?.updateProgress(percent: Double(done) / Double(max(1, total)), status: "Processing: \(currentFile)")
                        }
                    }
                )

            case .move:
                let dest = destination ?? FileManager.default.temporaryDirectory
                result = await FileOperationService.move(
                    items: items,
                    to: dest,
                    options: options,
                    progress: { currentFile, done, total, _, _ in
                        Task { @MainActor in
                            progressVC?.updateProgress(percent: Double(done) / Double(max(1, total)), status: "Processing: \(currentFile)")
                        }
                    }
                )
            }

            OperationMetricsManager.append(type: operation.rawValue, bytes: 0, files: result.processedURLs.count, start: startTime, end: Date())

            await MainActor.run {
                progressVC?.dismiss(nil)

                if !result.failures.isEmpty {
                    let summary = result.failures.prefix(8).joined(separator: "\n")
                        + (result.failures.count > 8 ? "\n… and \(result.failures.count - 8) more." : "")
                    self.delegate?.fileOperationsManager(self, didRequestPresentError: summary)
                }

                if let undo = result.undoRecord, let undoManager = self.delegate?.window?.undoManager {
                    undoManager.registerUndo(withTarget: undoManager) { _ in
                        FileOperationService.undo(undo)
                    }
                    switch operation {
                    case .copy: undoManager.setActionName("Copy")
                    case .move: undoManager.setActionName("Move")
                    case .delete: undoManager.setActionName("Move to Trash")
                    }
                }

                self.delegate?.fileOperationsManagerDidRequestRefresh(self)
                if operation == .move, let sourcePane = sourcePane {
                    self.delegate?.fileOperationsManagerDidRequestRefreshSource(self, sourcePane: sourcePane)
                }
            }
        }
    }
}

// MARK: - Folder drops (sidebar / outline)

/// Shared implementation for dropping files onto a folder row in the sidebar or the folder
/// tree. Those views used to call `FileManager.moveItem` directly while advertising a
/// *copy* cursor, with no validation, conflict handling or error reporting.
@MainActor
enum FileDropTransfer {
    /// File URLs on the dragging pasteboard (non-file URLs are ignored).
    static func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    /// The operation to show and perform, or `[]` if the drop is not allowed.
    /// Copies when ⌥ is held or the destination is on another volume (as Finder does).
    static func operation(for urls: [URL], destination: URL, optionKeyHeld: Bool, sourceMask: NSDragOperation) -> NSDragOperation {
        guard !urls.isEmpty, FileOperationsManager.isValidDestination(destination, for: urls) else { return [] }
        let isCopy = optionKeyHeld || urls.contains { !FileOperationService.isSameVolume($0, destination) }
        // Moving everything into the folder it already lives in would do nothing.
        if !isCopy, urls.allSatisfy({ FileOperation.isSameDirectory($0.deletingLastPathComponent(), destination) }) {
            return []
        }
        let desired: NSDragOperation = isCopy ? .copy : .move
        if sourceMask.contains(desired) { return desired }
        // A source that only offers copy can still be honoured as a copy; never turn a
        // requested copy into a move.
        return desired == .move && sourceMask.contains(.copy) ? .copy : []
    }

    /// Performs the transfer. Existing items are never overwritten; every failure is
    /// collected and shown to the user.
    @discardableResult
    static func perform(_ operation: NSDragOperation, urls: [URL], into destination: URL, window: NSWindow?) -> Bool {
        guard !urls.isEmpty else { return false }
        let isCopy = operation == .copy
        Task.detached(priority: .userInitiated) {
            let options = FileOperationService.CopyMoveOptions(autoRenameOnConflict: false, allowClone: true)
            let result: FileOperationService.OperationResult
            if isCopy {
                result = await FileOperationService.copy(items: urls, to: destination, options: options)
            } else {
                result = await FileOperationService.move(items: urls, to: destination, options: options)
            }

            await MainActor.run {
                if !result.failures.isEmpty {
                    let title = isCopy ? L10n.text("Some items could not be copied") : L10n.text("Some items could not be moved")
                    ErrorPresenter.present(failures: result.failures, title: title, window: window)
                }

                if let undo = result.undoRecord, let undoManager = window?.undoManager {
                    undoManager.registerUndo(withTarget: undoManager) { _ in
                        FileOperationService.undo(undo)
                    }
                    undoManager.setActionName(isCopy ? "Copy" : "Move")
                }
            }
        }
        return true
    }
}
