import XCTest
@testable import MacFileExplorer

@MainActor
final class TabBarControllerTests: XCTestCase {
    private var root: URL!
    private var folders: [String: URL] = [:]

    override func setUp() async throws {
        root = try makeTemporaryDirectory()
        for name in ["A", "B", "C"] {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            folders[name] = url
        }
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
    }

    private func subviews<View: NSView>(of view: NSView, as type: View.Type) -> [View] {
        view.subviews.flatMap { [$0 as? View].compactMap { $0 } + subviews(of: $0, as: type) }
    }

    private func tabView(in controller: TabBarController) throws -> NSTabView {
        try XCTUnwrap(subviews(of: controller.view, as: NSTabView.self).first)
    }

    private func labels(in controller: TabBarController) throws -> [String] {
        try tabView(in: controller).tabViewItems.map(\.label)
    }

    private func press(_ accessibilityLabel: String, in controller: TabBarController) throws {
        let button = try XCTUnwrap(subviews(of: controller.view, as: NSButton.self).first {
            $0.accessibilityLabel() == accessibilityLabel
        }, "No button called \(accessibilityLabel)")
        button.performClick(nil)
    }

    private func makeController(opening names: [String]) async throws -> TabBarController {
        let controller = TabBarController()
        _ = controller.view
        for name in names {
            let url = try XCTUnwrap(folders[name])
            controller.openInNewTab(url: url)
            try await waitUntil { controller.getCurrentPath() == url.path }
        }
        return controller
    }

    func testClosingATabToTheLeftKeepsTheCurrentTab() async throws {
        let controller = try await makeController(opening: ["A", "B", "C"])
        try press("B tab", in: controller)
        XCTAssertEqual(controller.getCurrentPath(), folders["B"]?.path)

        try press("Close A tab", in: controller)

        XCTAssertEqual(try labels(in: controller), ["B", "C"])
        XCTAssertEqual(controller.getCurrentPath(), folders["B"]?.path)
        XCTAssertEqual(try tabView(in: controller).selectedTabViewItem?.label, "B")
    }

    func testABackgroundTabRenamesOnlyItself() async throws {
        let controller = try await makeController(opening: ["A", "B"])
        let background = try XCTUnwrap(tabView(in: controller).tabViewItems.first?.viewController as? SplitPaneViewController)

        controller.splitPane(background, directoryDidChangeTo: try XCTUnwrap(folders["C"]).path)

        XCTAssertEqual(try labels(in: controller), ["C", "B"])
        XCTAssertEqual(controller.getCurrentPath(), folders["B"]?.path)
    }

    func testALocationOpensInANewTabWhenTheCurrentTabCannotShowFolders() async throws {
        let controller = try await makeController(opening: [])
        controller.addStartTab()
        XCTAssertNil(controller.getCurrentPath())
        let target = try XCTUnwrap(folders["A"])

        controller.navigateToLocation(target)
        try await waitUntil { controller.getCurrentPath() == target.path }

        XCTAssertEqual(try labels(in: controller), ["Start", "A"])
    }

    func testARefreshInABackgroundPaneDoesNotActivateIt() async throws {
        let splitPane = SplitPaneViewController()
        _ = splitPane.view
        let first = try XCTUnwrap(folders["A"]), second = try XCTUnwrap(folders["B"])
        splitPane.navigateToURL(first)
        splitPane.addPane(url: second)
        let backgroundPane = try XCTUnwrap(splitPane.splitViewItems.first?.viewController as? FileBrowserViewController)
        try await waitUntil { splitPane.currentPath == second.path && backgroundPane.currentPath == first.path }

        FileManager.default.createFile(atPath: first.appendingPathComponent("new.txt").path, contents: Data())
        backgroundPane.refreshCurrentDirectory()
        try await waitUntil { (backgroundPane.dataSource.rootItem?.children ?? []).contains { $0.name == "new.txt" } }

        XCTAssertEqual(splitPane.currentPath, second.path)
    }

    func testSessionSkipsMissingFoldersAndKeepsTheSelectedOne() throws {
        let suite = "TabBarControllerTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TabSessionStore(defaults: defaults)
        XCTAssertNil(store.load())
        let first = try XCTUnwrap(folders["A"]).path, second = try XCTUnwrap(folders["B"]).path

        store.save(TabSession(paths: [first, root.path + "/gone", second], selectedIndex: 2))
        XCTAssertEqual(store.load(), TabSession(paths: [first, second], selectedIndex: 1))

        store.save(TabSession(paths: [root.path + "/gone"], selectedIndex: 0))
        XCTAssertNil(store.load())
    }
}
