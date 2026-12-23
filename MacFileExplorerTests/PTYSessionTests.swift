import Darwin
import XCTest
@testable import MacFileExplorer

final class PTYSessionTests: XCTestCase {
    private var primary: Int32 = -1
    private var secondary: Int32 = -1

    override func setUpWithError() throws {
        XCTAssertEqual(openpty(&primary, &secondary, nil, nil, nil), 0)
        var attributes = termios()
        tcgetattr(secondary, &attributes)
        cfmakeraw(&attributes)
        tcsetattr(secondary, TCSANOW, &attributes)
    }

    override func tearDown() {
        if secondary >= 0 { close(secondary) }
    }

    func testSlowConsumer_ReceivesEverythingInOrder() {
        let expected = (0..<1_500_000).map { UInt8($0 % 251) } // several times the buffer limit
        let available = DispatchSemaphore(value: 0)
        let session = PTYSession(fileDescriptor: primary) { available.signal() }
        defer { session.close() }

        let output = secondary
        Thread.detachNewThread {
            expected.withUnsafeBytes { raw in
                var offset = 0
                while offset < raw.count {
                    let written = write(output, raw.baseAddress?.advanced(by: offset), min(4096, raw.count - offset))
                    if written <= 0 { return }
                    offset += written
                }
            }
        }

        var received: [UInt8] = []
        while received.count < expected.count {
            guard available.wait(timeout: .now() + 20) == .success else { break }
            var hasMore = true
            while hasMore {
                let part = session.drain(maxBytes: 32 * 1024)
                received += part.bytes
                hasMore = part.hasMore
                usleep(500)
            }
        }
        XCTAssertEqual(received.count, expected.count)
        XCTAssertTrue(received == expected, "Output was reordered or altered")
    }

    func testWrites_ArriveInOrder() {
        let session = PTYSession(fileDescriptor: primary) {}
        defer { session.close() }
        for word in ["one ", "two ", "three"] { session.write(Data(word.utf8)) }
        var received = ""
        var buffer = [UInt8](repeating: 0, count: 64)
        while received.count < 13 {
            let count = read(secondary, &buffer, buffer.count)
            guard count > 0 else { break }
            received += String(bytes: buffer[0..<count], encoding: .utf8) ?? ""
        }
        XCTAssertEqual(received, "one two three")
    }

    func testClose_ReleasesTheDescriptorAndIgnoresLaterWrites() throws {
        let descriptor = primary
        let session = PTYSession(fileDescriptor: descriptor) {}
        session.write(Data("before".utf8))
        session.close()
        session.close()

        let deadline = Date().addingTimeInterval(10)
        while fcntl(descriptor, F_GETFD) != -1, Date() < deadline { usleep(1000) }
        XCTAssertEqual(fcntl(descriptor, F_GETFD), -1, "The descriptor must be closed")

        // Stand a file in for whatever the system might open under the same number next.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: nil))
        defer { try? FileManager.default.removeItem(at: file) }
        let opened = open(file.path, O_RDWR)
        XCTAssertEqual(dup2(opened, descriptor), descriptor)
        session.write(Data("rm -rf something\n".utf8))
        usleep(50_000)
        XCTAssertEqual(try Data(contentsOf: file).count, 0)
        close(descriptor)
        if opened != descriptor { close(opened) }
    }

    func testCloseWhileReadingIsPaused_StillReleasesTheDescriptor() {
        let descriptor = primary
        let session = PTYSession(fileDescriptor: descriptor) {}
        let output = secondary
        _ = fcntl(output, F_SETFL, O_NONBLOCK)
        let block = [UInt8](repeating: 65, count: 4096)
        // Nobody drains, so this fills the session's buffer and then the kernel's.
        var stalled = 0
        while stalled < 200 {
            if write(output, block, block.count) > 0 { stalled = 0 } else { stalled += 1; usleep(1000) }
        }
        session.close()
        let deadline = Date().addingTimeInterval(10)
        while fcntl(descriptor, F_GETFD) != -1, Date() < deadline { usleep(1000) }
        XCTAssertEqual(fcntl(descriptor, F_GETFD), -1)
    }
}
