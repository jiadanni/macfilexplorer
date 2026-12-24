import XCTest
@testable import MacFileExplorer

/// Behaviour that once went wrong in the browser, exercised through a real window.
@MainActor
final class FileBrowserRegressionTests: XCTestCase {
    private var root: URL!
    private var settings: MockSettingsStore!
    private var window: NSWindow?

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("BrowserRegression-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        settings = MockSettingsStore()
        settings.startupFolder = root.path
    }

    override func tearDownWithError() throws {
        window?.contentViewController = nil
        window = nil
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFiles(_ names: String..., in folder: URL? = nil) throws {
        for name in names { try "x".write(to: (folder ?? root).appendingPathComponent(name), atomically: true, encoding: .utf8) }
    }

    private func makeFolder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func wait(_ what: String, line: UInt = #line, until condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try? await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(condition(), "Timed out: \(what)", line: line)
    }

    private func names(_ source: FileBrowserDataSource) -> [String]? { source.rootItem?.children?.map(\.name) }

    func testList_StartsBelowTheHeaderAndFillsTheWidth() async throws {
        try makeFiles("a.txt", "b.txt")
        let browser = await showBrowser(.list, expecting: 2)
        browser.view.layoutSubtreeIfNeeded()
        let outline = try XCTUnwrap(browser.outlineView)
        let clip = try XCTUnwrap(outline.enclosingScrollView?.contentView)
        XCTAssertEqual(clip.bounds.minY, -clip.contentInsets.top, accuracy: 0.5, "The header must not cover the first row")
        let columns = outline.tableColumns.filter { !$0.isHidden }.reduce(0) { $0 + $1.width }
        XCTAssertEqual(columns, clip.bounds.width, accuracy: 24)
    }

    private func showBrowser(_ mode: ViewMode, expecting count: Int) async -> FileBrowserViewController {
        settings.defaultViewMode = mode
        let browser = FileBrowserViewController(settings: settings)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = browser
        self.window = window
        await wait("first load") { browser.rootItem?.children?.count == count && (mode == .list || browser.collectionView != nil) }
        return browser
    }

    func testSelectionFollowsTheFileWhenItemsShift() async throws {
        for mode in [ViewMode.list, .icons] {
            try? FileManager.default.removeItem(at: root.appendingPathComponent("a"))
            try makeFiles("b", "c", "d")
            let browser = await showBrowser(mode, expecting: 3)
            if mode == .list {
                browser.outlineView.selectRowIndexes([1], byExtendingSelection: false)
            } else {
                browser.collectionView?.selectionIndexPaths = [IndexPath(item: 1, section: 0)]
            }
            XCTAssertEqual(browser.selectionCoordinator.selectedItems().map(\.name), ["c"])

            try makeFiles("a")
            await wait("live refresh in \(mode)") { browser.rootItem?.children?.count == 4 }
            XCTAssertEqual(browser.selectionCoordinator.selectedItems().map(\.name), ["c"], "\(mode)")

            browser.dataSource.setSort(column: AppConfig.ColumnID.name, ascending: false)
            XCTAssertEqual(browser.selectionCoordinator.selectedItems().map(\.name), ["c"], "\(mode) after sorting")
            browser.dataSource.setSort(column: AppConfig.ColumnID.name, ascending: true)
        }
    }

    func testSelectionDoesNotCarryIntoAnotherFolder() async throws {
        let folder = try makeFolder("folder")
        try makeFiles("one", "two", in: folder)
        try makeFiles("b")
        let browser = await showBrowser(.list, expecting: 2)
        browser.outlineView.selectRowIndexes([0], byExtendingSelection: false)
        browser.navigateToURL(folder)
        await wait("navigation") { browser.rootItem?.children?.count == 2 && browser.rootItem?.url.path == folder.path }
        XCTAssertEqual(browser.outlineView.selectedRowIndexes, [])
    }

    func testFailedNavigationDoesNotKeepShowingTheOldFolder() async throws {
        try makeFiles("keep.txt")
        let source = FileBrowserDataSource(currentDirectory: root, settings: settings)
        let delegate = MockDataSourceDelegate()
        source.delegate = delegate
        source.navigate(to: root)
        await wait("load") { self.names(source) == ["keep.txt"] }
        source.navigate(to: root.appendingPathComponent("missing"))
        await wait("failure") { delegate.didReceiveError }
        XCTAssertNil(source.rootItem)
    }

    func testClearingASearchAfterARefreshBringsEveryItemBack() async throws {
        let folder = try makeFolder("folder")
        try makeFiles("match inside", in: folder)
        try makeFiles("match", "other")
        let source = FileBrowserDataSource(currentDirectory: root, settings: settings)
        source.navigate(to: root)
        await wait("load") { self.names(source)?.count == 3 }
        source.searchFilter = "match"
        XCTAssertEqual(names(source), ["match"])

        try makeFiles("another match")
        await wait("live refresh") { self.names(source) == ["another match", "match"] }
        source.searchFilter = ""
        XCTAssertEqual(names(source), ["another match", "folder", "match", "other"])
    }

    func testBusyFolderStillRefreshes() async throws {
        let source = FileBrowserDataSource(currentDirectory: root, settings: settings)
        source.navigate(to: root)
        await wait("load") { source.rootItem != nil }
        // Changes arrive faster than the quiet period for longer than the maximum wait.
        for index in 0..<32 {
            try makeFiles("file\(index)")
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertGreaterThan(names(source)?.count ?? 0, 0, "A folder that never goes quiet must still update")
    }

    func testLargeFolderSortsInTheBackground() async throws {
        for index in 0..<600 { try makeFiles(String(format: "f%03d", index)) }
        let source = FileBrowserDataSource(currentDirectory: root, settings: settings)
        source.navigate(to: root)
        await wait("load") { self.names(source)?.count == 600 }
        source.setSort(column: AppConfig.ColumnID.name, ascending: false)
        await wait("sort") { self.names(source)?.first == "f599" }
        XCTAssertEqual(names(source)?.last, "f000")
    }

    func testSortPreferencesDropTheOldestFolderFirst() {
        settings.folderSortPreferences = Dictionary(uniqueKeysWithValues: (0..<500).map { ("/z\($0)", "NameColumn|asc|\(1_000 + $0)") })
        settings.folderSortPreferences["/a-recent"] = "NameColumn|asc|\(Int(Date().timeIntervalSince1970))"
        let source = FileBrowserDataSource(currentDirectory: root, settings: settings)
        source.persistSortPreferences()
        XCTAssertEqual(settings.folderSortPreferences.count, 500)
        XCTAssertNotNil(settings.folderSortPreferences["/a-recent"])
        XCTAssertNotNil(settings.folderSortPreferences[root.path])
        XCTAssertNil(settings.folderSortPreferences["/z0"])
    }

    func testLinkToFolderIsListedAsFolder() throws {
        let target = try makeFolder("target")
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: target)
        try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("broken").path, withDestinationPath: "/nowhere-\(UUID())")
        let item = FileItem(url: root)
        item.loadChildren()
        let isDirectory = Dictionary(uniqueKeysWithValues: (item.children ?? []).map { ($0.name, $0.isDirectory) })
        XCTAssertEqual(isDirectory, ["target": true, "link": true, "broken": false])
    }

    func testSizingTheNameColumnInCodeIsNotAUserResize() async throws {
        try makeFiles("short")
        let folder = try makeFolder("folder")
        try makeFiles(String(repeating: "long", count: 30), in: folder)
        let browser = await showBrowser(.list, expecting: 2)
        let column = try XCTUnwrap(browser.outlineView.tableColumn(withIdentifier: .init(AppConfig.ColumnID.name)))
        let before = column.width
        browser.navigateToURL(folder)
        await wait("navigation") { browser.rootItem?.url.path == folder.path && browser.rootItem?.children?.count == 1 }
        XCTAssertGreaterThan(column.width, before, "The column must still size itself after the first folder")
    }

    // MARK: - Panes and tabs

    private final class PaneDelegate: SplitPaneViewControllerDelegate {
        var paths: [String] = []
        func splitPane(_ splitPane: SplitPaneViewController, directoryDidChangeTo path: String) { paths.append(path) }
        func splitPaneOpenInNewTab(url: URL) {}
        func splitPane(_ splitPane: SplitPaneViewController, didUpdateSelection selectedCount: Int, totalSize: Int64) {}
        func splitPane(_ splitPane: SplitPaneViewController, didUpdateDiskSpace diskSpace: String?) {}
        func splitPaneDidRequestAddToFavorites(item: FileItem) {}
        func splitPaneDidRequestOpenTerminal(at path: String) {}
    }

    func testRefreshOfABackgroundPaneDoesNotActivateIt() async throws {
        let left = try makeFolder("left"), right = try makeFolder("right")
        try makeFiles("one", in: left)
        let split = SplitPaneViewController()
        let delegate = PaneDelegate()
        split.delegate = delegate
        _ = split.view
        split.navigateToURL(left)
        let background = try XCTUnwrap(split.children.first as? FileBrowserViewController)
        await wait("left") { background.rootItem?.url.path == left.path && background.rootItem?.children?.count == 1 }
        background.outlineView.selectRowIndexes([0], byExtendingSelection: false)

        split.addPane(url: right)
        let active = try XCTUnwrap(split.children.last as? FileBrowserViewController)
        await wait("right") { active.rootItem?.url.path == right.path }
        XCTAssertEqual(split.currentPath, right.path)

        delegate.paths = []
        try makeFiles("a new file", in: left)
        await wait("background refresh") { background.rootItem?.children?.count == 2 }
        XCTAssertEqual(split.currentPath, right.path)
        XCTAssertEqual(delegate.paths, [])
    }

    func testForwardWorksAfterBack() async throws {
        let folder = try makeFolder("folder")
        let split = SplitPaneViewController()
        _ = split.view
        split.navigateToURL(root)
        split.navigateToURL(folder)
        split.goBack()
        XCTAssertEqual(split.currentPath, root.path)
        split.goForward()
        XCTAssertEqual(split.currentPath, folder.path)
    }

    // MARK: - Smaller pieces

    func testFilterUnitMatchesTheShownValue() {
        typealias Unit = FilterPanelViewController.SizeUnit
        XCTAssertEqual(Unit.best(for: []), .megabytes)
        XCTAssertEqual(Unit.best(for: [5 << 20]), .megabytes)
        XCTAssertEqual(Unit.best(for: [5 << 20, 3 << 10]), .kilobytes)
        XCTAssertEqual(Unit.best(for: [2 << 30]), .gigabytes)
        XCTAssertEqual(Unit.megabytes.byteCount(of: "5"), 5 << 20)
        XCTAssertNil(Unit.gigabytes.byteCount(of: "9223372036854775807"), "Overflow must not crash")
        XCTAssertNil(Unit.megabytes.byteCount(of: ""))
    }

    func testTabSessionDropsMissingFoldersAndKeepsTheSelection() throws {
        let suite = "TabSession-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TabSessionStore(defaults: defaults)
        XCTAssertNil(store.load())
        let kept = try makeFolder("kept")
        store.save(TabSession(paths: ["/missing-\(UUID())", root.path, kept.path], selectedIndex: 2))
        XCTAssertEqual(store.load(), TabSession(paths: [root.path, kept.path], selectedIndex: 1))
    }

    func testFolderSizesAreMeasuredOnceAndRemembered() async throws {
        let calls = Atomic<Int>(wrappedValue: 0)
        let loader = FolderSizeLoader(measure: { _, _ in calls.wrappedValue += 1; return 42 })
        let first = FileItem(url: root)
        var completed = false
        loader.requestSize(of: first) { completed = true }
        await wait("measurement") { completed }
        XCTAssertEqual(first.size, 42)
        let second = FileItem(url: root)
        loader.requestSize(of: second) { XCTFail("Known sizes are filled in at once") }
        XCTAssertEqual(second.size, 42)
        XCTAssertEqual(calls.wrappedValue, 1)
    }

    func testPreviewDoesNotAccumulateConstraintsOrBlockOnPipes() async throws {
        try makeFiles("a.txt")
        let pipe = root.appendingPathComponent("pipe.pdf")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        let preview = PreviewPaneViewController()
        _ = preview.view
        func count(_ view: NSView) -> Int { view.constraints.count + view.subviews.reduce(0) { $0 + count($1) } }
        func content() -> Int { count(preview.view) }

        let empty = content()
        let file = FileItem(url: root.appendingPathComponent("a.txt"))
        preview.previewFile(file)
        await wait("text preview") { content() > empty }
        let once = content()
        for _ in 0..<30 { preview.previewFile(file) }
        await wait("text preview again") { content() >= once }
        XCTAssertEqual(content(), once)

        let start = Date()
        preview.previewFile(FileItem(url: pipe))
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        await wait("fallback card") { content() > empty }
    }
}
