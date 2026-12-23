import Darwin
import Foundation

/// Owns the master side of a pseudo-terminal: reading with backpressure, ordered writes and
/// an orderly close.
///
/// - Output is never discarded. When the consumer falls behind, reading is suspended, the
///   kernel buffer fills and the child process blocks, exactly as with a real terminal.
/// - The descriptor is closed only after queued writes have run and the read source has been
///   cancelled, so neither can touch a number the system has already reused.
final class PTYSession: @unchecked Sendable {
    private static let highWater = 256 * 1024
    private static let lowWater = 64 * 1024
    /// A full PTY that accepts nothing for this long means the program is not reading.
    private static let writeStallLimitMicroseconds = 5_000_000
    private static let writeRetryMicroseconds: useconds_t = 1000

    private let fileDescriptor: Int32
    private let readQueue = DispatchQueue(label: "com.macfileexplorer.terminal.read")
    private let writeQueue = DispatchQueue(label: "com.macfileexplorer.terminal.write")
    private let source: DispatchSourceRead

    // Guarded by `lock`.
    private let lock = NSLock()
    private var buffer: [UInt8] = []
    private var isSuspended = false
    private var isClosed = false
    private var isNotified = false
    private var reachedEnd = false

    /// Called on the read queue when output becomes available. It is not called again until
    /// `drain(maxBytes:)` has emptied the buffer.
    private let onDataAvailable: @Sendable () -> Void

    /// Takes ownership of `fileDescriptor`; nobody else may close it.
    init(fileDescriptor: Int32, onDataAvailable: @escaping @Sendable () -> Void) {
        self.fileDescriptor = fileDescriptor
        self.onDataAvailable = onDataAvailable
        _ = fcntl(fileDescriptor, F_SETFL, fcntl(fileDescriptor, F_GETFL) | O_NONBLOCK)
        source = DispatchSource.makeReadSource(fileDescriptor: fileDescriptor, queue: readQueue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { Darwin.close(fileDescriptor) }
        source.resume()
    }

    deinit {
        close()
    }

    // MARK: - Reading

    private func readAvailable() {
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = read(fileDescriptor, &chunk, chunk.count)
            if count > 0 {
                guard store(chunk[0..<count]) else { return }
            } else if count < 0, errno == EINTR {
                continue
            } else {
                // EOF, or EIO once the shell has exited: nothing more will arrive.
                if count == 0 || errno != EAGAIN { suspendReading() }
                return
            }
        }
    }

    /// Buffers `bytes` and wakes the consumer. Returns false when reading must pause.
    private func store(_ bytes: ArraySlice<UInt8>) -> Bool {
        lock.lock()
        guard !isClosed else { lock.unlock(); return false }
        buffer.append(contentsOf: bytes)
        let notify = !isNotified
        isNotified = true
        let isFull = buffer.count >= Self.highWater
        if isFull, !isSuspended {
            isSuspended = true
            source.suspend()
        }
        lock.unlock()
        if notify { onDataAvailable() }
        return !isFull
    }

    private func suspendReading() {
        lock.lock()
        defer { lock.unlock() }
        reachedEnd = true
        guard !isClosed, !isSuspended else { return }
        isSuspended = true
        source.suspend()
    }

    /// Removes up to `maxBytes` of buffered output, resuming the read side when there is room.
    /// Returns the bytes and whether more are still waiting.
    func drain(maxBytes: Int) -> (bytes: [UInt8], hasMore: Bool) {
        lock.lock()
        defer { lock.unlock() }
        let count = min(maxBytes, buffer.count)
        let bytes = Array(buffer[0..<count])
        buffer.removeFirst(count)
        if isSuspended, !reachedEnd, !isClosed, buffer.count <= Self.lowWater {
            isSuspended = false
            source.resume()
        }
        if buffer.isEmpty { isNotified = false }
        return (bytes, !buffer.isEmpty)
    }

    // MARK: - Writing

    /// Queues `data`; writes run in order and never block the caller. Ignored after `close()`.
    func write(_ data: Data) {
        // Enqueue under the lock: anything accepted here runs before the descriptor closes.
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return }
        writeQueue.async { [self] in performWrite(data) }
    }

    private func performWrite(_ data: Data) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            var stalled = 0
            // The master is non-blocking: handle partial writes and a full PTY buffer
            // instead of silently dropping the rest of the input.
            while offset < raw.count {
                let written = Darwin.write(fileDescriptor, base.advanced(by: offset), raw.count - offset)
                if written > 0 {
                    offset += written
                    stalled = 0
                } else if written < 0, errno == EINTR {
                    continue
                } else if written < 0, errno == EAGAIN, stalled < Self.writeStallLimitMicroseconds, !closed {
                    stalled += Int(Self.writeRetryMicroseconds)
                    usleep(Self.writeRetryMicroseconds)
                } else {
                    logError("Writing to the shell failed", detail: String(cString: strerror(errno)), to: .terminal)
                    return
                }
            }
        }
    }

    private var closed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isClosed
    }

    // MARK: - Closing

    /// Stops accepting output and closes the descriptor once queued writes have run.
    /// Returns immediately; safe to call more than once.
    func close() {
        lock.lock()
        guard !isClosed else { lock.unlock(); return }
        isClosed = true
        let wasSuspended = isSuspended
        isSuspended = false
        lock.unlock()

        let source = source
        writeQueue.async {
            source.cancel()
            // A suspended source never delivers its cancel handler, and may not be released.
            if wasSuspended { source.resume() }
        }
    }
}
