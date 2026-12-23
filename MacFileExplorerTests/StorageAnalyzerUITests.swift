import XCTest
@testable import MacFileExplorer

@MainActor
final class StorageAnalyzerUITests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeItem(_ name: String, bytes: Int = 0) throws -> StorageItem {
        let url = directory.appendingPathComponent(name)
        try Data(count: bytes).write(to: url)
        return try StorageItem(url: url)
    }

    // MARK: - Context menu targets

    func testMenuTargets_ClickOutsideSelection_UsesOnlyTheClickedRow() throws {
        let items = try ["a", "b", "c"].map { try makeItem($0) }
        let targets = StorageListViewController.menuTargets(clickedRow: 2, selectedRows: [0, 1], items: items)
        XCTAssertEqual(targets.map(\.name), ["c"])
    }

    func testMenuTargets_ClickInsideSelection_UsesTheSelection() throws {
        let items = try ["a", "b", "c"].map { try makeItem($0) }
        let targets = StorageListViewController.menuTargets(clickedRow: 1, selectedRows: [0, 1], items: items)
        XCTAssertEqual(targets.map(\.name), ["a", "b"])
    }

    func testMenuTargets_NoClickedRow_UsesTheSelection() throws {
        let items = try ["a", "b"].map { try makeItem($0) }
        XCTAssertEqual(StorageListViewController.menuTargets(clickedRow: -1, selectedRows: [1], items: items).map(\.name), ["b"])
        XCTAssertTrue(StorageListViewController.menuTargets(clickedRow: 9, selectedRows: [], items: items).isEmpty)
    }

    func testTrashConfirmation_NamesTheItems() {
        XCTAssertTrue(StorageTrash.confirmationText(for: ["report.pdf"]).contains("report.pdf"))
        let many = StorageTrash.confirmationText(for: (1...10).map { "file\($0)" })
        XCTAssertTrue(many.contains("file8"))
        XCTAssertFalse(many.contains("file9"))
        XCTAssertTrue(many.contains("2 more"))
    }

    // MARK: - Sorting

    func testOrdering_IsStrictForEqualValues_InBothDirections() throws {
        let first = try makeItem("a")
        let second = try makeItem("b")
        for column in ["name", "size", "percentage", "items", "modified", "type"] {
            for ascending in [true, false] {
                XCTAssertFalse(StorageListViewController.isOrdered(first, before: first, column: column, ascending: ascending))
                let forward = StorageListViewController.isOrdered(first, before: second, column: column, ascending: ascending)
                let backward = StorageListViewController.isOrdered(second, before: first, column: column, ascending: ascending)
                XCTAssertFalse(forward && backward, "\(column) ascending: \(ascending)")
            }
        }
    }

    // MARK: - Drill-down

    func testDrillUp_ReturnsToTheParentAndReportsWhetherItCanGoBack() throws {
        let root = try StorageItem(url: directory)
        let folderURL = directory.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let folder = try StorageItem(url: folderURL)
        root.addChild(folder)
        folder.addChild(try makeItem("inside"))

        let recorder = ListDelegateRecorder()
        let list = StorageListViewController()
        list.delegate = recorder
        _ = list.view

        list.setRootItem(root)
        list.drillDown(to: folder)
        XCTAssertEqual(list.visibleItemNames, ["inside"])
        list.drillUp()
        XCTAssertEqual(list.visibleItemNames, ["folder"])
        XCTAssertEqual(recorder.canGoBack, [false, true, false])
    }

    // MARK: - Minimum size

    func testMinimumSize_ConvertsClampsAndDoesNotOverflow() {
        let convert = StorageScopeSelectionViewController.minimumSizeBytes(fromMegabytes:)
        XCTAssertEqual(convert("5"), 5 * 1024 * 1024)
        XCTAssertEqual(convert(""), 0)
        XCTAssertEqual(convert("abc"), 0)
        XCTAssertEqual(convert("-5"), 0)
        XCTAssertEqual(convert("9223372036854775807"), .max)
    }
}

private final class ListDelegateRecorder: StorageListViewDelegate {
    var canGoBack: [Bool] = []
    func listViewDidSelectItem(_ item: StorageItem) {}
    func listViewDidDoubleClickItem(_ item: StorageItem) {}
    func listViewDidRequestAction(_ action: StorageAction, items: [StorageItem]) {}
    func listViewDidChangeLocation(canGoBack: Bool) { self.canGoBack.append(canGoBack) }
}
