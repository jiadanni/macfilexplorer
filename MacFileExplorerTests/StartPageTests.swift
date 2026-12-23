import XCTest
@testable import MacFileExplorer

@MainActor
final class StartPageTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeFile(_ path: String, bytes: Int) throws {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
    }

    private func buttons(in view: NSView) -> [NSButton] {
        view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) }
    }

    // MARK: - New Folder

    func testCreateFolder_CreatesAndOpensIt() {
        let controller = StartViewController(settings: MockSettingsStore())
        let recorder = StartDelegateRecorder()
        controller.delegate = recorder

        controller.createFolder(named: "Created", in: directory)

        var isDirectory: ObjCBool = false
        let url = directory.appendingPathComponent("Created")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue)
        XCTAssertEqual(recorder.opened.map(\.lastPathComponent), ["Created"])
    }

    // MARK: - Favorites widget

    func testFavoritesWidget_FoldersWithTheSameName_OpenTheirOwnFolder() throws {
        let first = directory.appendingPathComponent("one/Project")
        let second = directory.appendingPathComponent("two/Project")
        for url in [first, second] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        let settings = MockSettingsStore()
        settings.favoriteWidgetFolders = [first.path, second.path]
        let widget = FavoritesWidgetView(settings: settings)
        let recorder = WidgetDelegateRecorder()
        widget.delegate = recorder

        let cards = buttons(in: widget).filter { $0.accessibilityLabel() == "Project" }
        XCTAssertEqual(cards.count, 2)
        cards.forEach { $0.performClick(nil) }

        XCTAssertEqual(recorder.opened.map(\.path), [first.path, second.path])
    }

    func testFavoritesWidget_DoesNotAddAFolderTwice() {
        let settings = MockSettingsStore()
        settings.favoriteWidgetFolders = ["/"]
        let widget = FavoritesWidgetView(settings: settings)
        widget.addFolder(url: directory)
        widget.addFolder(url: directory)
        XCTAssertEqual(settings.favoriteWidgetFolders, ["/", directory.path])
    }

    // MARK: - Storage scanner

    func testScanner_CountsExcludedFoldersOnlyOnce() throws {
        try makeFile("Library/data.bin", bytes: 100_000)
        try makeFile("Library/Developer/sdk.bin", bytes: 400_000)
        let library = directory.appendingPathComponent("Library")
        let developer = library.appendingPathComponent("Developer")
        let scanner = StorageOverviewScanner(categories: [
            .init(name: "Developer", roots: [developer]),
            .init(name: "System Data", roots: [library], excluded: [developer])
        ])

        let sizes = try XCTUnwrap(scanner.measureCategories())
        XCTAssertEqual(sizes.map(\.name), ["Developer", "System Data"])
        XCTAssertGreaterThanOrEqual(sizes[0].size, 400_000)
        XCTAssertLessThan(sizes[1].size, 400_000)
        XCTAssertFalse(sizes.contains { $0.isEstimate })
    }

    func testStandardCategories_ExcludeDeveloperFromLibraryAndDataVolumeFromSystem() throws {
        let categories = StorageOverviewScanner.standardCategories(home: directory)
        let systemData = try XCTUnwrap(categories.first { $0.name == "System Data" })
        XCTAssertEqual(systemData.excluded.map(\.path), [directory.appendingPathComponent("Library/Developer").path])
        XCTAssertEqual(categories.first { $0.name == "macOS" }?.excluded.map(\.path), ["/System/Volumes"])
    }

    func testScanner_MarksCappedCategoryAsEstimate() throws {
        for index in 0..<5 { try makeFile("files/\(index)", bytes: 10_000) }
        let category = StorageOverviewScanner.Category(name: "Files", roots: [directory.appendingPathComponent("files")])

        XCTAssertEqual(StorageOverviewScanner(categories: [category], itemLimit: 3).measureCategories()?.first?.isEstimate, true)
        XCTAssertEqual(StorageOverviewScanner(categories: [category], itemLimit: 5).measureCategories()?.first?.isEstimate, false)

        let estimate = StorageOverviewWidgetView.StorageCategory(name: "Files", size: 1, isEstimate: true, color: .red)
        XCTAssertEqual(estimate.caption, "Files (estimate)")
    }

    func testScanner_StopsWhenCancelled() async throws {
        try makeFile("files/one", bytes: 10)
        let scanner = StorageOverviewScanner(categories: [.init(name: "Files", roots: [directory])])
        let task = Task.detached { () -> [StorageOverviewScanner.CategorySize]? in
            while !Task.isCancelled { await Task.yield() }
            return scanner.measureCategories()
        }
        task.cancel()
        let sizes = await task.value
        XCTAssertNil(sizes)
    }

    // MARK: - Storage widget

    func testStorageWidget_WithoutFullDiskAccess_DoesNotScan() async throws {
        let counter = ScanCounter()
        let widget = StorageOverviewWidgetView(hasFullDiskAccess: { false }, scan: counter.scan, cache: .init())
        widget.refresh()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(counter.count, 0)
        XCTAssertFalse(buttons(in: widget).isEmpty, "offers to enable Full Disk Access")
    }

    func testStorageWidget_RefreshDoesNotStartASecondScan() async throws {
        let counter = ScanCounter()
        let cache = StorageOverviewWidgetView.Cache()
        let widget = StorageOverviewWidgetView(hasFullDiskAccess: { true }, scan: counter.scan, cache: cache)
        widget.refresh()
        try await waitUntil { cache.overview != nil }
        widget.refresh()
        let otherPage = StorageOverviewWidgetView(hasFullDiskAccess: { true }, scan: counter.scan, cache: cache)
        otherPage.refresh()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(counter.count, 1)
    }

    // MARK: - Lifetime

    func testWidget_IsReleasedAndIgnoresLaterAccentChanges() {
        weak var released: GettingStartedWidgetView?
        autoreleasepool {
            let widget = GettingStartedWidgetView()
            released = widget
        }
        XCTAssertNil(released)
        NotificationCenter.default.post(name: .accentColorDidChangeNotification, object: nil)
    }
}

private final class StartDelegateRecorder: StartViewControllerDelegate {
    var opened: [URL] = []
    func startViewDidRequestNavigate(to url: URL) { opened.append(url) }
    func startViewDidRequestOpenSettings() {}
}

private final class WidgetDelegateRecorder: StartWidgetDelegate {
    var opened: [URL] = []
    func widgetDidRequestAction(_ action: StartWidgetAction, widget: StartWidgetView) {
        if case .openFolder(let url) = action { opened.append(url) }
    }
    func widgetDidRequestNavigation(to url: URL) {}
    func widgetDidRequestDismiss(_ widget: StartWidgetView) {}
}

private final class ScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var scans = 0
    var count: Int { lock.withLock { scans } }

    @Sendable func scan() -> StorageOverviewScanner.Overview? {
        lock.withLock { scans += 1 }
        return .init(volumeName: "Test", totalCapacity: 100, availableCapacity: 50, categories: [])
    }
}
