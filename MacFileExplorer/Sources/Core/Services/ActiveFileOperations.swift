import Foundation

/// Every file operation that is currently changing the disk.
///
/// Work registers itself here when it starts, so quitting can stop it cleanly no matter
/// which view started it. Sudden termination stays disabled while anything is registered.
final class ActiveFileOperations: @unchecked Sendable {
    static let shared = ActiveFileOperations()

    struct Entry {
        /// Asks the work to stop. Work that cannot be interrupted ignores the request.
        let cancel: @Sendable () -> Void
        /// Returns once the work has stopped touching the disk.
        let waitUntilFinished: @Sendable () async -> Void
    }

    private let lock = NSLock()
    private var entries: [UUID: Entry] = [:]

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    var isEmpty: Bool { count < 1 }

    func begin(_ entry: Entry) -> UUID {
        let id = UUID()
        ProcessInfo.processInfo.disableSuddenTermination()
        lock.lock()
        entries[id] = entry
        lock.unlock()
        return id
    }

    func end(_ id: UUID) {
        lock.lock()
        let removed = entries.removeValue(forKey: id) != nil
        lock.unlock()
        if removed { ProcessInfo.processInfo.enableSuddenTermination() }
    }

    func cancelAllAndWait() async {
        let running = snapshot()
        running.forEach { $0.cancel() }
        for entry in running {
            await entry.waitUntilFinished()
        }
    }

    private func snapshot() -> [Entry] {
        lock.lock()
        defer { lock.unlock() }
        return Array(entries.values)
    }
}
