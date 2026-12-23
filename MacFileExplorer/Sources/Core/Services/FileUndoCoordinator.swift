import Cocoa

/// Registers file operations with an `UndoManager` and runs undo and redo off the main thread.
@MainActor
enum FileUndoCoordinator {
    typealias Completion = @MainActor (_ failures: [String]) -> Void

    /// - Parameter completion: called after every undo or redo, with whatever could not be reverted.
    static func register(_ record: FileOperationService.UndoRecord?,
                         actionName: String,
                         undoManager: UndoManager?,
                         completion: @escaping Completion) {
        guard let record, let undoManager else { return }
        let step = Step(record: record, actionName: actionName, completion: completion)
        step.register(with: undoManager)
    }

    /// One entry on the undo stack. `UndoManager` needs the redo action registered
    /// synchronously, before the undo has finished and its inverse is known, so the step
    /// chains the work and each direction starts from the previous one's outcome.
    private final class Step {
        private var pending: Task<FileOperationService.UndoRecord?, Never>
        private let actionName: String
        private let completion: Completion

        init(record: FileOperationService.UndoRecord, actionName: String, completion: @escaping Completion) {
            self.pending = Task { record }
            self.actionName = actionName
            self.completion = completion
        }

        @MainActor
        func register(with undoManager: UndoManager) {
            undoManager.registerUndo(withTarget: undoManager) { manager in
                MainActor.assumeIsolated {
                    self.register(with: manager)
                    self.revert()
                }
            }
            undoManager.setActionName(actionName)
        }

        @MainActor
        private func revert() {
            let previous = pending
            let work = Task.detached(priority: .userInitiated) { () -> FileOperationService.UndoOutcome in
                guard let record = await previous.value else {
                    return FileOperationService.UndoOutcome(inverse: nil, failures: [])
                }
                return FileOperationService.undo(record)
            }
            let token = ActiveFileOperations.shared.begin(
                .init(cancel: {}, waitUntilFinished: { _ = await work.value })
            )
            pending = Task { await work.value.inverse }
            Task { @MainActor [completion] in
                let outcome = await work.value
                ActiveFileOperations.shared.end(token)
                completion(outcome.failures)
            }
        }
    }
}
