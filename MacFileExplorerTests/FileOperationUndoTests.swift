import XCTest
@testable import MacFileExplorer

@MainActor
final class FileOperationUndoTests: XCTestCase {
    private var root: URL!
    private var source: URL!
    private var destination: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("FileOperationUndo-\(UUID().uuidString)").resolvingSymlinksInPath()
        source = root.appendingPathComponent("source")
        destination = root.appendingPathComponent("destination")
        for folder in [source!, destination!] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
    }

    private func makeFile(_ name: String, _ text: String = "content") throws -> URL {
        let url = source.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func isLink(_ url: URL) -> Bool {
        (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private func names(in folder: URL) throws -> [String] {
        try fm.contentsOfDirectory(atPath: folder.path).sorted()
    }

    // MARK: - Links

    func testCopyAndDuplicateKeepLinks() async throws {
        let folder = source.appendingPathComponent("folder")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let folderLink = source.appendingPathComponent("folderLink")
        let fileLink = source.appendingPathComponent("fileLink")
        try fm.createSymbolicLink(at: folderLink, withDestinationURL: folder)
        try fm.createSymbolicLink(at: fileLink, withDestinationURL: try makeFile("file.txt"))

        for sameVolume in [true, false] {
            let target = root.appendingPathComponent("target-\(sameVolume)")
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            let copy = FileOperation(type: .copy, sourceFiles: [folderLink, fileLink], destination: target)
            copy.sameVolumeCheckOverride = { _, _ in sameVolume }
            let result = await copy.run()
            XCTAssertTrue(result.failures.isEmpty)
            XCTAssertTrue(isLink(target.appendingPathComponent("folderLink")))
            XCTAssertTrue(isLink(target.appendingPathComponent("fileLink")))
        }

        let duplicate = await FileOperation(duplicating: [fileLink]).run()
        XCTAssertTrue(isLink(try XCTUnwrap(duplicate.destinationURLs.first)))
    }

    // MARK: - Partial results

    func testOneFailureDoesNotStopOrHideTheOtherItems() async throws {
        let first = try makeFile("a.txt"), clash = try makeFile("b.txt"), last = try makeFile("c.txt")
        try "existing".write(to: destination.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)

        let result = await FileOperation(type: .move, sourceFiles: [first, clash, last], destination: destination).run()

        XCTAssertFalse(result.succeeded)
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertEqual(try names(in: source), ["b.txt"])
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("b.txt"), encoding: .utf8), "existing")

        let outcome = FileOperationService.undo(try XCTUnwrap(result.undoRecord))
        XCTAssertTrue(outcome.failures.isEmpty)
        XCTAssertEqual(try names(in: source), ["a.txt", "b.txt", "c.txt"], "Finished items can be undone after a partial failure")
        XCTAssertEqual(try names(in: destination), ["b.txt"])
    }

    func testReplacedItemIsLeftAlone() async throws {
        let file = try makeFile("a.txt", "chosen")
        let chosenID = FileOperation.itemID(at: file)
        let replacement = try makeFile("replacement", "other")
        _ = try fm.replaceItemAt(file, withItemAt: replacement, options: .usingNewMetadataOnly)
        try XCTSkipIf(FileOperation.itemID(at: file) == chosenID, "The file system kept the identity")

        let result = await FileOperation(type: .move, sourceFiles: [file], destination: destination, expectedIDs: [chosenID]).run()

        XCTAssertEqual(result.failures.count, 1)
        XCTAssertTrue(fm.fileExists(atPath: file.path))
        XCTAssertEqual(try names(in: destination), [])
    }

    func testMoveKeepsSourceWhenMetadataCannotBeCopied() async throws {
        let file = try makeFile("a.txt")
        let move = FileOperation(type: .move, sourceFiles: [file], destination: destination)
        move.sameVolumeCheckOverride = { _, _ in false }
        move.metadataCopyOverride = { _, _ in EIO }

        let result = await move.run()

        XCTAssertFalse(result.failures.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: file.path), "The only complete copy must survive")
    }

    // MARK: - Undo and redo

    /// Undoes or redoes, then waits for the background work to report back.
    private func revert(_ action: () -> Void, _ finished: @escaping () -> Int) async {
        let before = finished()
        action()
        let deadline = Date().addingTimeInterval(5)
        while finished() == before, Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(finished(), before + 1, "Undo or redo did not finish")
    }

    private func assertUndoRedoRoundTrip(_ record: FileOperationService.UndoRecord?, before: [String], after: [String],
                                         in folder: URL, line: UInt = #line) async throws {
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        undoManager.beginUndoGrouping()
        var finished = 0
        var failures: [String] = []
        FileUndoCoordinator.register(record, actionName: "Test", undoManager: undoManager) { failures += $0; finished += 1 }
        undoManager.endUndoGrouping()

        for _ in 0..<2 {
            await revert({ undoManager.undo() }, { finished })
            XCTAssertEqual(try names(in: folder), before, line: line)
            XCTAssertTrue(undoManager.canRedo, line: line)
            await revert({ undoManager.redo() }, { finished })
            XCTAssertEqual(try names(in: folder), after, line: line)
        }
        XCTAssertEqual(failures, [], line: line)
        // Leave nothing behind in the user's Trash.
        await revert({ undoManager.undo() }, { finished })
    }

    func testMoveCanBeUndoneAndRedone() async throws {
        let result = await FileOperation(type: .move, sourceFiles: [try makeFile("a.txt")], destination: destination).run()
        try await assertUndoRedoRoundTrip(result.undoRecord, before: ["a.txt"], after: [], in: source)
    }

    func testRenameCanBeUndoneAndRedone() async throws {
        let (_, record) = try FileOperationService.rename(item: try makeFile("a.txt"), to: "b.txt")
        try await assertUndoRedoRoundTrip(record, before: ["a.txt"], after: ["b.txt"], in: source)
    }

    func testTrashCanBeUndoneAndRedone() async throws {
        let result = FileOperationService.moveToTrash(items: [try makeFile("a.txt")])
        try XCTSkipIf(result.undoRecord == nil, "No Trash on this volume")
        try await assertUndoRedoRoundTrip(result.undoRecord, before: ["a.txt"], after: [], in: source)
    }

    // MARK: - Quitting

    func testRunningOperationsAreTrackedAndStopped() async throws {
        let registry = ActiveFileOperations()
        XCTAssertEqual(registry.count, 0)
        let cancelled = Atomic<Bool>(wrappedValue: false)
        let token = registry.begin(.init(cancel: { cancelled.wrappedValue = true }, waitUntilFinished: {}))
        XCTAssertEqual(registry.count, 1)
        await registry.cancelAllAndWait()
        XCTAssertTrue(cancelled.wrappedValue)
        registry.end(token)
        XCTAssertEqual(registry.count, 0)
    }

    func testDialogIsReleasedAfterCompletion() async throws {
        let file = try makeFile("a.txt")
        weak var dialog: FileCopyMoveDialog?
        let settings = MockSettingsStore()
        settings.confirmCopyOperations = true
        let manager = FileOperationsManager(delegate: nil, settings: settings)
        autoreleasepool {
            manager.perform(.copy, items: [file], destination: destination, currentDirectory: destination)
            dialog = NSApp?.windows.compactMap { $0.windowController as? FileCopyMoveDialog }.last
        }
        XCTAssertNotNil(dialog)
        let deadline = Date().addingTimeInterval(8)
        while dialog != nil, Date() < deadline { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertNil(dialog, "The dialog and its operation must not outlive the copy")
        XCTAssertEqual(try names(in: destination), ["a.txt"])
    }
}
