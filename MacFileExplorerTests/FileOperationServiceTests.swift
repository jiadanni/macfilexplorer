import XCTest
@testable import MacFileExplorer

final class FileOperationServiceTests: XCTestCase {
    var tempDirectory: URL!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let temp = tempDirectory {
            try? FileManager.default.removeItem(at: temp)
        }
        super.tearDown()
    }

    func testDuplicateFileAndUndo() async throws {
        let fileURL = tempDirectory.appendingPathComponent("test.txt")
        try "Hello World".write(to: fileURL, atomically: true, encoding: .utf8)

        let result = await FileOperation(duplicating: [fileURL]).run()
        let dupURL = try XCTUnwrap(result.destinationURLs.first)
        let undoRecord = try XCTUnwrap(result.undoRecord)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dupURL.path))
        XCTAssertEqual(try String(contentsOf: dupURL, encoding: .utf8), "Hello World")

        // Undo duplication
        FileOperationService.undo(undoRecord)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dupURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testRenameFileAndUndo() throws {
        let fileURL = tempDirectory.appendingPathComponent("initial.txt")
        try "Content".write(to: fileURL, atomically: true, encoding: .utf8)

        let (renamedURL, undoRecord) = try FileOperationService.rename(item: fileURL, to: "renamed.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // Undo rename
        FileOperationService.undo(undoRecord)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamedURL.path))
    }

    func testMoveToTrashAndUndo() throws {
        let fileURL = tempDirectory.appendingPathComponent("trash_me.txt")
        try "Trash Content".write(to: fileURL, atomically: true, encoding: .utf8)

        let result = FileOperationService.moveToTrash(items: [fileURL])
        XCTAssertTrue(result.succeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertNotNil(result.undoRecord)

        // Undo trash
        if let undo = result.undoRecord {
            FileOperationService.undo(undo)
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
            XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), "Trash Content")
        }
    }
}
