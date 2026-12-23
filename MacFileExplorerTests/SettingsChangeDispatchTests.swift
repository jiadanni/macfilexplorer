import XCTest
@testable import MacFileExplorer

final class SettingsChangeDispatchTests: XCTestCase {
    private final class Recorder: SettingsStoreDelegate {
        var events: [String] = []
        var changedKeys: [Set<UserDefaults.Keys>] = []

        func settingsStore(_ settingsStore: SettingsStoreProtocol, previewPaneVisibilityDidChange isVisible: Bool) { events.append("preview \(isVisible)") }
        func settingsStore(_ settingsStore: SettingsStoreProtocol, hiddenFilesStateDidChange isVisible: Bool) { events.append("hidden \(isVisible)") }
        func settingsStoreDidUpdateGlobalFolderColor(_ settingsStore: SettingsStoreProtocol) { events.append("folderColor") }
        func settingsStore(_ settingsStore: SettingsStoreProtocol, showFileExtensionsDidChange show: Bool) { events.append("extensions \(show)") }
        func settingsStore(_ settingsStore: SettingsStoreProtocol, easySelectDidChange enabled: Bool) { events.append("easySelect \(enabled)") }
        func settingsStoreDidUpdateAccentColor(_ settingsStore: SettingsStoreProtocol) { events.append("accent") }
        func settingsStore(_ settingsStore: SettingsStoreProtocol, terminalVisibilityDidChange isVisible: Bool) { events.append("terminal \(isVisible)") }
        func settingsStore(_ settingsStore: SettingsStoreProtocol, didChangeValuesForKeys keys: Set<UserDefaults.Keys>) { changedKeys.append(keys) }
    }

    private var suiteName: String!
    private var store: SettingsStore!
    private var recorder: Recorder!

    override func setUp() {
        super.setUp()
        suiteName = "com.macfileexplorer.dispatch.tests.\(UUID().uuidString)"
        store = SettingsStore(defaults: UserDefaults(suiteName: suiteName)!)
        recorder = Recorder()
        store.addDelegate(recorder)
    }

    override func tearDown() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        recorder = nil
        store = nil
        super.tearDown()
    }

    private func countPosts(of name: Notification.Name, during work: () -> Void) -> Int {
        var count = 0
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in count += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        work()
        return count
    }

    func testTypedSetterRawWriteAndRemovalEachNotifyOnce() {
        let key = UserDefaults.Keys.showFileExtensions.rawValue
        store.showFileExtensions = false
        XCTAssertEqual(recorder.events, ["extensions false"])
        store.setValue(true, forKey: key)
        XCTAssertEqual(recorder.events, ["extensions false", "extensions true"])
        store.setValue(false, forKey: key)
        store.removeValue(forKey: key)
        XCTAssertEqual(recorder.events.last, "extensions true") // back to the default
        XCTAssertEqual(recorder.events.count, 4)
        XCTAssertEqual(recorder.changedKeys, Array(repeating: [.showFileExtensions], count: 4))
    }

    func testRawWritesReachTheMatchingCallback() {
        for key in [UserDefaults.Keys.showPreviewPane, .hiddenFilesState, .terminalIsVisible, .enableEasySelect] {
            store.setValue(true, forKey: key.rawValue)
        }
        XCTAssertEqual(recorder.events, ["preview true", "hidden true", "terminal true", "easySelect true"])
    }

    func testGrayscaleIconsRefreshThroughTheFolderColorCallbackByDefault() {
        store.useGrayscaleIcons = true
        XCTAssertEqual(recorder.events, ["folderColor"])
    }

    func testEveryToolbarKeyPostsTheToolbarNotification() {
        let keys: [UserDefaults.Keys] = [
            .showBackForwardButtons, .showViewModeButton, .showHiddenFilesButton, .showSplitButtons, .showPreviewPaneButton,
            .showNewFolderButton, .showSortButton, .showStorageAnalyzerButton, .showOpenTerminalButton
        ]
        for key in keys {
            let posts = countPosts(of: .toolbarSettingsDidChangeNotification) { store.setValue(false, forKey: key.rawValue) }
            XCTAssertEqual(posts, 1, "\(key)")
        }
    }

    func testApplyAnnouncesAllChangesOnce() {
        let pending = PendingSettings(settingsStore: store)
        pending.setValue(false, forKey: UserDefaults.Keys.showSortButton.rawValue)
        pending.setValue(false, forKey: UserDefaults.Keys.showOpenTerminalButton.rawValue)
        pending.setValue(true, forKey: UserDefaults.Keys.useGrayscaleWindowControls.rawValue)
        XCTAssertTrue(recorder.changedKeys.isEmpty)

        var windowPosts = 0
        let toolbarPosts = countPosts(of: .toolbarSettingsDidChangeNotification) {
            windowPosts = countPosts(of: .didChangeWindowControlAppearance) { pending.applyChanges() }
        }

        XCTAssertEqual(toolbarPosts, 1)
        XCTAssertEqual(windowPosts, 1)
        XCTAssertEqual(recorder.changedKeys, [[.showSortButton, .showOpenTerminalButton, .useGrayscaleWindowControls]])
    }

    func testResetAnnouncesTheDefaults() {
        store.hiddenFilesState = true
        recorder.events = []
        recorder.changedKeys = []

        store.resetToDefaults()

        XCTAssertEqual(recorder.events, ["hidden false"])
        XCTAssertEqual(recorder.changedKeys, [[.hiddenFilesState]])
    }

    func testKeysOutsideTheSchemaAreNotAnnounced() {
        store.setValue("x", forKey: "somethingElse")
        XCTAssertTrue(recorder.changedKeys.isEmpty)
    }
}
