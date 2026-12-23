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
        let expectedIDs = items.map { FileOperation.itemID(at: $0) }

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
                        self.execute(ExecutionRequest(operation: operation, items: items, destination: destination ?? currentDirectory, sourcePane: sourcePane, expectedIDs: expectedIDs))
                    }
                }
            } else {
                showTransferDialog(for: makeTransfer(operation, items: items, destination: destination ?? currentDirectory, expectedIDs: expectedIDs),
                                   operation: operation, sourcePane: sourcePane)
            }
        } else {
            execute(ExecutionRequest(operation: operation, items: items, destination: destination ?? currentDirectory, sourcePane: sourcePane, expectedIDs: expectedIDs))
        }
    }

    /// Copies each item next to itself.
    func duplicate(_ items: [URL]) {
        guard !items.isEmpty else { return }
        runWithProgress(FileOperation(duplicating: items), actionName: L10n.text("Duplicate"), metric: "duplicate", sourcePane: nil)
    }

    private func makeTransfer(_ operation: FileOperationType, items: [URL], destination: URL, expectedIDs: [FileID?]) -> FileOperation {
        FileOperation(type: operation == .move ? .move : .copy,
                      sourceFiles: items,
                      destination: destination,
                      conflictPolicy: settings.autoRenameOnConflict ? .rename(maxAttempts: AppConfig.Limits.maxAutoRenameAttempts) : .fail,
                      expectedIDs: expectedIDs)
    }

    private func showTransferDialog(for transfer: FileOperation, operation: FileOperationType, sourcePane: FileBrowserViewController?) {
        let startTime = Date()
        let dialog = FileCopyMoveDialog(operation: transfer)
        let dialogID = ObjectIdentifier(dialog)
        activeDialogs[dialogID] = dialog
        dialog.onClose = { [weak self] in
            self?.activeDialogs[dialogID] = nil
        }
        dialog.onCompletion = { [weak self] result in
            // The dialog has already shown any failures.
            self?.finish(result, actionName: Self.actionName(for: operation), metric: operation.rawValue, startTime: startTime,
                         sourcePane: operation == .move ? sourcePane : nil, presentsFailures: false)
        }

        if let hostWindow = delegate?.window, let sheet = dialog.window {
            hostWindow.beginSheet(sheet, completionHandler: nil)
        } else {
            // Fallback if no window available (shouldn't happen in normal flow)
            dialog.showWindow(nil)
        }
    }

    private struct ExecutionRequest {
        let operation: FileOperationType
        let items: [URL]
        let destination: URL
        let sourcePane: FileBrowserViewController?
        let expectedIDs: [FileID?]
    }

    private func execute(_ request: ExecutionRequest) {
        guard request.operation == .delete else {
            runWithProgress(makeTransfer(request.operation, items: request.items, destination: request.destination, expectedIDs: request.expectedIDs),
                            actionName: Self.actionName(for: request.operation), metric: request.operation.rawValue,
                            sourcePane: request.operation == .move ? request.sourcePane : nil)
            return
        }
        let startTime = Date()
        let items = request.items
        let expectedIDs = request.expectedIDs
        let work = Task.detached(priority: .userInitiated) { () -> FileOperationService.OperationResult in
            // Never trash something that replaced the item the user selected.
            var unchanged: [URL] = []
            var failures: [String] = []
            for (url, expected) in zip(items, expectedIDs) {
                if let expected, FileOperation.itemID(at: url) != expected {
                    failures.append("'\(url.lastPathComponent)': changed after it was selected, so it was not deleted.")
                } else {
                    unchanged.append(url)
                }
            }
            let result = FileOperationService.moveToTrash(items: unchanged)
            return FileOperationService.OperationResult(
                succeeded: result.succeeded && failures.isEmpty,
                processedURLs: result.processedURLs,
                destinationURLs: result.destinationURLs,
                failures: failures + result.failures,
                undoRecord: result.undoRecord
            )
        }
        let token = ActiveFileOperations.shared.begin(.init(cancel: {}, waitUntilFinished: { _ = await work.value }))
        Task { @MainActor in
            let result = await work.value
            ActiveFileOperations.shared.end(token)
            self.finish(result, actionName: Self.actionName(for: .delete), metric: FileOperationType.delete.rawValue, startTime: startTime, sourcePane: nil)
        }
    }

    private func runWithProgress(_ transfer: FileOperation, actionName: String, metric: String, sourcePane: FileBrowserViewController?) {
        let startTime = Date()
        let progressVC = settings.showOperationProgress ? ProgressViewController() : nil
        if let progressVC {
            progressVC.onCancel = { [weak transfer] in transfer?.cancel() }
            transfer.delegate = progressVC
            delegate?.fileOperationsManager(self, didRequestPresentSheet: progressVC)
        }
        Task { @MainActor in
            let result = await transfer.run()
            if progressVC?.presentingViewController != nil { progressVC?.dismiss(nil) }
            self.finish(result, actionName: actionName, metric: metric, startTime: startTime, sourcePane: sourcePane)
        }
    }

    private static func actionName(for operation: FileOperationType) -> String {
        switch operation {
        case .copy: return L10n.text("Copy")
        case .move: return L10n.text("Move")
        case .delete: return L10n.text("Move to Trash")
        }
    }

    /// Reports, registers undo and refreshes. Every operation ends here.
    private func finish(_ result: FileOperationService.OperationResult, actionName: String, metric: String, startTime: Date,
                        sourcePane: FileBrowserViewController?, presentsFailures: Bool = true) {
        OperationMetricsManager.append(type: metric, bytes: result.bytesCopied, files: result.processedURLs.count, start: startTime, end: Date())
        if presentsFailures, !result.failures.isEmpty {
            delegate?.fileOperationsManager(self, didRequestPresentError: FileOperationService.summary(of: result.failures))
        }
        registerUndo(result.undoRecord, actionName: actionName)
        delegate?.fileOperationsManagerDidRequestRefresh(self)
        if let sourcePane {
            delegate?.fileOperationsManagerDidRequestRefreshSource(self, sourcePane: sourcePane)
        }
    }

    /// Makes a finished change undoable in the delegate's window.
    func registerUndo(_ record: FileOperationService.UndoRecord?, actionName: String) {
        FileUndoCoordinator.register(record, actionName: actionName, undoManager: delegate?.window?.undoManager) { [weak self] failures in
            guard let self else { return }
            if !failures.isEmpty {
                self.delegate?.fileOperationsManager(self, didRequestPresentError: FileOperationService.summary(of: failures))
            }
            self.delegate?.fileOperationsManagerDidRequestRefresh(self)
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
        let transfer = FileOperation(type: isCopy ? .copy : .move, sourceFiles: urls, destination: destination,
                                     expectedIDs: urls.map { FileOperation.itemID(at: $0) })
        Task { @MainActor in
            let result = await transfer.run()
            let title = isCopy ? L10n.text("Some items could not be copied") : L10n.text("Some items could not be moved")
            ErrorPresenter.present(failures: result.failures, title: title, window: window)
            FileUndoCoordinator.register(result.undoRecord, actionName: isCopy ? L10n.text("Copy") : L10n.text("Move"),
                                         undoManager: window?.undoManager) { failures in
                ErrorPresenter.present(failures: failures, title: L10n.text("Some changes could not be undone"), window: window)
            }
        }
        return true
    }
}
