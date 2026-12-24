import XCTest
@testable import MacFileExplorer

@MainActor
final class SidebarTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = try makeTemporaryDirectory()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Favorites

    private func favoritePaths(_ settings: SettingsStoreProtocol) -> [String] {
        let controller = FavoritesViewController(settings: settings)
        _ = controller.view
        return controller.favoriteItems.map { $0.url.path }
    }

    func testFavorites_NothingSaved_ShowsDefaultsWithoutSavingThem() {
        let settings = SavedSettingsStore()
        XCTAssertEqual(favoritePaths(settings).count, 5)
        XCTAssertTrue(settings.sidebarFavorites.isEmpty)
    }

    func testFavorites_SavedList_IsShownExactly_SoRemovedDefaultsStayRemoved() {
        let settings = SavedSettingsStore()
        settings.sidebarFavorites = ["/Applications", directory.path]
        XCTAssertEqual(favoritePaths(settings), ["/Applications", directory.path])
    }

    func testFavorites_SavedEmptyList_StaysEmpty() {
        let settings = SavedSettingsStore()
        settings.savedValues[UserDefaults.Keys.sidebarFavorites.rawValue] = [String]()
        XCTAssertTrue(favoritePaths(settings).isEmpty)
    }

    func testAddFavorite_SavesDefaultsPlusTheNewFolder() {
        let settings = SavedSettingsStore()
        let controller = FavoritesViewController(settings: settings)
        _ = controller.view
        controller.addFavorite(item: FileItem(url: directory))
        XCTAssertEqual(settings.sidebarFavorites.count, 6)
        XCTAssertEqual(settings.sidebarFavorites.last, directory.path)
    }

    // MARK: - Sections

    func testVisibleSections_FollowSettings() {
        let settings = MockSettingsStore()
        XCTAssertEqual(SidebarSection.visible(in: settings), [.favorites, .locations])
        settings.sidebarOrder = 1
        XCTAssertEqual(SidebarSection.visible(in: settings), [.locations, .favorites])
        settings.showLocations = false
        XCTAssertEqual(SidebarSection.visible(in: settings), [.favorites])
        settings.showFavorites = false
        XCTAssertEqual(SidebarSection.visible(in: settings), [])
    }

    func testSidebar_AppliesSectionSettingsLive() async throws {
        let settings = MockSettingsStore()
        let sidebar = SidebarViewController(settings: settings)
        _ = sidebar.view
        sidebar.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(sidebar.visibleSections, [.favorites, .locations])

        settings.showFavorites = false
        sidebar.settingsStore(settings, didChangeValuesForKeys: [.showFavorites, .sidebarOrder])
        try await waitUntil { sidebar.visibleSections == [.locations] }
        sidebar.view.layoutSubtreeIfNeeded()

        settings.showFavorites = true
        settings.sidebarOrder = 1
        sidebar.settingsStore(settings, didChangeValuesForKeys: [.showFavorites, .sidebarOrder])
        try await waitUntil { sidebar.visibleSections == [.locations, .favorites] }
        sidebar.view.layoutSubtreeIfNeeded()
    }

    func testSidebar_ListsShowEveryRowAndDoNotScrollThemselves() {
        let table = SidebarTableView()
        table.addTableColumn(NSTableColumn(identifier: .init("only")))
        table.rowHeight = SidebarMetrics.rowHeight
        table.headerView = nil
        let rows = RowCount(12)
        table.dataSource = rows
        let list = SidebarListView(list: table)
        table.reloadData()
        XCTAssertGreaterThanOrEqual(list.intrinsicContentSize.height, 12 * SidebarMetrics.rowHeight)
        XCTAssertFalse(list.hasVerticalScroller)
    }

    private final class RowCount: NSObject, NSTableViewDataSource {
        let count: Int
        init(_ count: Int) { self.count = count }
        func numberOfRows(in tableView: NSTableView) -> Int { count }
    }

    // MARK: - Locations

    func testLocations_LoadOffMainThread_AndReloadWhenAVolumeIsMounted() async throws {
        let recorder = VolumeRecorder()
        let controller = LocationsViewController(settings: MockSettingsStore(), loadVolumes: recorder.load)
        _ = controller.view
        try await waitUntil { controller.driveItems.map(\.name) == ["Disk 1"] }

        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didMountNotification, object: NSWorkspace.shared)
        try await waitUntil { controller.driveItems.map(\.name) == ["Disk 2"] }

        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didUnmountNotification, object: NSWorkspace.shared)
        try await waitUntil { controller.driveItems.map(\.name) == ["Disk 3"] }
        XCTAssertFalse(recorder.ranOnMainThread)
    }

    func testEjectAll_SkipsInternalSystemAndFixedVolumes() {
        let volumes = [
            MountedVolume(name: "Macintosh HD", url: URL(fileURLWithPath: "/"), isEjectable: true),
            MountedVolume(name: "Internal", url: URL(fileURLWithPath: "/Volumes/Internal"), isEjectable: true, isInternal: true),
            MountedVolume(name: "Share", url: URL(fileURLWithPath: "/Volumes/Share")),
            MountedVolume(name: "USB", url: URL(fileURLWithPath: "/Volumes/USB"), isEjectable: true)
        ]
        XCTAssertEqual(MountedVolume.ejectAllCandidates(in: volumes).map(\.name), ["USB"])
    }

    func testEjectAll_NeverOffersTheStartupVolumeOfThisMac() {
        XCTAssertFalse(MountedVolume.ejectAllCandidates(in: MountedVolume.loadAll()).contains { $0.url.path == "/" })
    }

    func testEject_ReportsFailuresAndSkipsVolumesAlreadyGone() {
        let volumes = ["A", "B", "Gone"].map { MountedVolume(name: $0, url: URL(fileURLWithPath: "/Volumes/\($0)")) }
        var ejected: [String] = []
        let failures = MountedVolume.eject(volumes, using: { url in
            ejected.append(url.lastPathComponent)
            if url.lastPathComponent == "B" { throw CocoaError(.fileWriteUnknown) }
        }, isMounted: { $0.lastPathComponent != "Gone" })

        XCTAssertEqual(ejected, ["A", "B"])
        XCTAssertEqual(failures.count, 1)
        XCTAssertTrue(failures[0].hasPrefix("B:"))
    }

    // MARK: - Folder outline

    private func makeOutline() throws -> (FolderOutlineViewController, SidebarDelegateRecorder) {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Home/Desktop/Work"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Home/.hidden"), withIntermediateDirectories: true)
        let outline = FolderOutlineViewController(settings: MockSettingsStore(), rootURL: directory)
        let recorder = SidebarDelegateRecorder()
        outline.delegate = recorder
        return (outline, recorder)
    }

    private func selectedName(_ outline: FolderOutlineViewController) -> String? {
        let row = outline.outlineView.selectedRow
        return row < 0 ? nil : (outline.outlineView.item(atRow: row) as? FileItem)?.name
    }

    func testOutline_ShowingAFolder_SelectsItWithoutNavigating() async throws {
        let (outline, recorder) = try makeOutline()
        outline.expandToCurrentDirectory(url: directory.appendingPathComponent("Home/Desktop"), force: true)
        try await waitUntil { self.selectedName(outline) == "Desktop" }
        XCTAssertTrue(recorder.selected.isEmpty)
    }

    func testOutline_LatestFolderWins() async throws {
        let (outline, recorder) = try makeOutline()
        outline.expandToCurrentDirectory(url: directory.appendingPathComponent("Home/Desktop/Work"), force: true)
        outline.expandToCurrentDirectory(url: directory.appendingPathComponent("Home"), force: true)
        try await waitUntil { self.selectedName(outline) == "Home" }
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(selectedName(outline), "Home")
        XCTAssertTrue(recorder.selected.isEmpty)
    }

    func testOutline_FolderNotInTree_SelectsNothingAndDoesNotNavigate() async throws {
        let (outline, recorder) = try makeOutline()
        outline.expandToCurrentDirectory(url: directory.appendingPathComponent("Home"), force: true)
        try await waitUntil { self.selectedName(outline) == "Home" }
        outline.expandToCurrentDirectory(url: directory.appendingPathComponent("Home/.hidden"), force: true)
        try await waitUntil { self.selectedName(outline) == nil }
        XCTAssertTrue(recorder.selected.isEmpty)
    }

    func testOutline_UserSelection_Navigates() async throws {
        let (outline, recorder) = try makeOutline()
        _ = outline.view
        try await waitUntil { outline.outlineView.numberOfRows == 1 }
        outline.outlineView.selectRowIndexes([0], byExtendingSelection: false)
        XCTAssertEqual(recorder.selected.map(\.lastPathComponent), ["Home"])
    }
}

/// Behaves like the real store: a saved list is also visible through `value(forKey:)`.
private final class SavedSettingsStore: MockSettingsStore {
    var savedValues: [String: Any] = [:]
    override func value(forKey key: String) -> Any? { savedValues[key] }
}

private final class SidebarDelegateRecorder: SidebarDelegate {
    var selected: [URL] = []
    func sidebarDidSelectLocation(_ url: URL) { selected.append(url) }
}

private final class VolumeRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var mainThread = false

    var ranOnMainThread: Bool { lock.withLock { mainThread } }

    @Sendable func load() -> [MountedVolume] {
        lock.withLock {
            count += 1
            mainThread = mainThread || Thread.isMainThread
            return [MountedVolume(name: "Disk \(count)", url: URL(fileURLWithPath: "/Volumes/Disk"))]
        }
    }
}
