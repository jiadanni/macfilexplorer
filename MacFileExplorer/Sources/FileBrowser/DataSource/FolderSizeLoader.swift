import Foundation

/// Measures folders one at a time for the Size column, and remembers the results briefly so
/// that a live refresh does not walk the same trees again.
@MainActor
final class FolderSizeLoader {
    private struct Measurement {
        let size: Int64
        let date: Date
    }

    private let lifetime: TimeInterval
    private let measure: @Sendable (URL, () -> Bool) -> Int64
    private var cache: [URL: Measurement] = [:]
    private var queue: [(item: FileItem, completion: () -> Void)] = []
    private var worker: Task<Void, Never>?
    private static let maximumCacheEntries = 2_000

    init(lifetime: TimeInterval = 300,
         measure: @escaping @Sendable (URL, () -> Bool) -> Int64 = { FileItem.calculateDirectorySize(at: $0, isCancelled: $1) }) {
        self.lifetime = lifetime
        self.measure = measure
    }

    deinit {
        worker?.cancel()
    }

    /// Fills in `item.size` at once if it is known, otherwise measures it and calls `completion`.
    func requestSize(of item: FileItem, completion: @escaping () -> Void) {
        if let known = cache[item.url], Date().timeIntervalSince(known.date) < lifetime {
            item.size = known.size
            return
        }
        guard !queue.contains(where: { $0.item === item }) else { return }
        queue.append((item, completion))
        startIfNeeded()
    }

    func cancelAll() {
        queue.removeAll()
        worker?.cancel()
        worker = nil
    }

    private func startIfNeeded() {
        guard worker == nil else { return }
        let measure = self.measure
        worker = Task { @MainActor [weak self] in
            while let next = self?.queue.first {
                let url = next.item.url
                let walk = Task.detached(priority: .utility) { measure(url) { Task.isCancelled } }
                let size = await withTaskCancellationHandler { await walk.value } onCancel: { walk.cancel() }
                guard !Task.isCancelled, let self else { return }
                if self.cache.count >= Self.maximumCacheEntries { self.cache.removeAll() }
                self.cache[url] = Measurement(size: size, date: Date())
                next.item.size = size
                self.queue.removeFirst()
                next.completion()
            }
            self?.worker = nil
        }
    }
}
