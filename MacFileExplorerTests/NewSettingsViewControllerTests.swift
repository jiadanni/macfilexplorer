import XCTest
@testable import MacFileExplorer

/// Runs the Preferences UI against a throwaway defaults suite.
final class NewSettingsViewControllerTests: XCTestCase {
    private var suiteName: String!
    private var store: SettingsStore!
    private var pending: PendingSettings!

    override func setUp() {
        super.setUp()
        suiteName = "com.macfileexplorer.settingsui.tests.\(UUID().uuidString)"
        store = SettingsStore(defaults: UserDefaults(suiteName: suiteName)!)
        pending = PendingSettings(settingsStore: store)
    }

    override func tearDown() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        pending = nil
        store = nil
        super.tearDown()
    }

    private func makePanes() -> [SettingsPaneViewController] {
        [
            GeneralSettingsViewController(pending: pending), AppearanceSettingsViewController(pending: pending),
            TabsSettingsViewController(pending: pending), ToolbarSettingsViewController(pending: pending),
            FileOperationsSettingsViewController(pending: pending), GoMenuSettingsViewController(pending: pending),
            TerminalSettingsViewController(pending: pending), SidebarSettingsViewController(pending: pending),
            ContextMenuSettingsViewController(pending: pending),
            AdvancedSettingsViewController(pending: pending, transferPresenter: SettingsTransferPresenter(pending: pending))
        ]
    }

    private func descendants<View: NSView>(of root: NSView, as type: View.Type) -> [View] {
        root.subviews.flatMap { ([$0 as? View].compactMap { $0 }) + descendants(of: $0, as: type) }
    }

    private func checkbox(_ key: UserDefaults.Keys, in controller: NSViewController) -> NSButton? {
        descendants(of: controller.view, as: NSButton.self).first { $0.identifier?.rawValue == key.rawValue }
    }

    // MARK: Panes

    func testOpeningPanesWritesAndStagesNothing() {
        for pane in makePanes() { _ = pane.view }

        XCTAssertFalse(pending.hasChanges())
        for key in UserDefaults.Keys.allCases {
            XCTAssertNil(store.value(forKey: key.rawValue), "\(key) was written by opening a pane")
        }
    }

    func testCheckboxesShowTheDefaultsTheStoreUses() {
        for pane in makePanes() {
            for button in descendants(of: pane.view, as: NSButton.self) {
                guard let key = button.identifier.flatMap({ UserDefaults.Keys(rawValue: $0.rawValue) }) else { continue }
                XCTAssertEqual(button.state == .on, key.defaultBoolValue, "\(key)")
            }
        }
        XCTAssertFalse(store.restoreTabsOnReopen)
        XCTAssertFalse(UserDefaults.Keys.restoreTabsOnReopen.defaultBoolValue)
    }

    func testClickingACheckboxStagesItAndANewPaneShowsTheStagedValue() throws {
        let first = try XCTUnwrap(checkbox(.restoreTabsOnReopen, in: TabsSettingsViewController(pending: pending)))
        XCTAssertEqual(first.state, .off)
        let pane = TabsSettingsViewController(pending: pending)
        try XCTUnwrap(checkbox(.restoreTabsOnReopen, in: pane)).performClick(nil)

        XCTAssertEqual(pending.getValue(forKey: UserDefaults.Keys.restoreTabsOnReopen.rawValue) as? Bool, true)
        XCTAssertNil(store.value(forKey: UserDefaults.Keys.restoreTabsOnReopen.rawValue))
        let reopened = TabsSettingsViewController(pending: pending)
        XCTAssertEqual(checkbox(.restoreTabsOnReopen, in: reopened)?.state, .on)
    }

    func testOtherControlsShowStagedValues() throws {
        pending.setValue(1, forKey: UserDefaults.Keys.sidebarOrder.rawValue)
        pending.setValue(5, forKey: UserDefaults.Keys.maximumPanes.rawValue)
        pending.setValue("columns", forKey: UserDefaults.Keys.defaultViewMode.rawValue)
        pending.setValue(AppConfig.ColumnID.size, forKey: UserDefaults.Keys.defaultSortColumn.rawValue)
        pending.setValue(true, forKey: UserDefaults.Keys.useGrayscaleIcons.rawValue)

        let sidebar = SidebarSettingsViewController(pending: pending)
        XCTAssertEqual(descendants(of: sidebar.view, as: NSSegmentedControl.self).first?.selectedSegment, 1)
        let advanced = AdvancedSettingsViewController(pending: pending, transferPresenter: SettingsTransferPresenter(pending: pending))
        XCTAssertEqual(descendants(of: advanced.view, as: NSStepper.self).first?.integerValue, 5)
        let popups = descendants(of: GeneralSettingsViewController(pending: pending).view, as: NSPopUpButton.self)
        XCTAssertEqual(popups.map(\.titleOfSelectedItem), ["Columns", "Size"])
        XCTAssertEqual(checkbox(.useGrayscaleIcons, in: AppearanceSettingsViewController(pending: pending))?.state, .on)
    }

    func testSidebarOrderIsStaged() {
        let control = NSSegmentedControl(labels: ["A", "B"], trackingMode: .selectOne, target: nil, action: nil)
        control.selectedSegment = 1
        SidebarSettingsViewController(pending: pending).sidebarOrderChanged(control)
        XCTAssertEqual(pending.int(for: .sidebarOrder), 1)
    }

    func testUseStartPageRemovesTheStoredStartupFolderOnApply() {
        store.startupFolder = "/tmp"
        let general = GeneralSettingsViewController(pending: pending)
        _ = general.view

        general.resetStartupFolder(self)
        XCTAssertEqual(store.startupFolder, "/tmp")
        XCTAssertNil(pending.string(for: .startupFolder))

        pending.applyChanges()
        XCTAssertNil(store.startupFolder)
        XCTAssertTrue(store.showStartOnLaunch)
    }

    // MARK: Containers

    func testApplyButtonTracksStagedChangesInBothHosts() throws {
        for showsTransferButtons in [true, false] { // window, tab
            let panel = SettingsPanelViewController(pending: pending, showsTransferButtons: showsTransferButtons)
            _ = panel.view
            XCTAssertFalse(panel.buttonBar.applyButton.isEnabled)

            pending.setValue(false, forKey: UserDefaults.Keys.showStatusBar.rawValue)
            XCTAssertTrue(panel.buttonBar.applyButton.isEnabled)

            panel.buttonBar.applyButton.performClick(nil)
            XCTAssertFalse(panel.buttonBar.applyButton.isEnabled)
            XCTAssertFalse(store.showStatusBar)
        }
    }

    func testClosingTheWindowDiscardsStagedChanges() throws {
        let controller = SettingsWindowController(pending: pending)
        pending.setValue(false, forKey: UserDefaults.Keys.showStatusBar.rawValue)

        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(window.contentLayoutRect.size, NSSize(width: 800, height: 650))
        window.close()

        XCTAssertFalse(pending.hasChanges())
        XCTAssertTrue(store.showStatusBar)
    }

    func testDiscardingRestoresTheVisiblePane() {
        let panel = SettingsPanelViewController(pending: pending, showsTransferButtons: true)
        _ = panel.view
        panel.settingsViewController.settingsSidebarDidSelectSection(.tabs)
        checkbox(.restoreTabsOnReopen, in: panel)?.performClick(nil)
        XCTAssertTrue(pending.hasChanges())

        panel.discardChanges()

        XCTAssertEqual(panel.settingsViewController.currentSection, .tabs)
        XCTAssertEqual(checkbox(.restoreTabsOnReopen, in: panel)?.state, .off)
    }

    // MARK: Import and reset

    func testResetClearsStagedChangesAndReloadsTheVisiblePane() {
        store.restoreTabsOnReopen = true
        let settings = SettingsViewController(pending: pending)
        _ = settings.view
        settings.settingsSidebarDidSelectSection(.tabs)
        XCTAssertEqual(checkbox(.restoreTabsOnReopen, in: settings)?.state, .on)
        pending.setValue(false, forKey: UserDefaults.Keys.showStatusBar.rawValue)

        settings.transferPresenter.resetToDefaults()

        XCTAssertFalse(pending.hasChanges())
        XCTAssertFalse(store.restoreTabsOnReopen)
        XCTAssertEqual(checkbox(.restoreTabsOnReopen, in: settings)?.state, .off)
    }

    func testImportClearsStagedChangesOnlyWhenTheFileIsReadable() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let presenter = SettingsTransferPresenter(pending: pending)
        var reloads = 0
        presenter.onStoreReplaced = { reloads += 1 }
        pending.setValue(true, forKey: UserDefaults.Keys.showStatusBar.rawValue)

        try Data("[]".utf8).write(to: url)
        XCTAssertThrowsError(try presenter.importSettings(from: url))
        XCTAssertTrue(pending.hasChanges())
        XCTAssertEqual(reloads, 0)

        try Data(#"{"showStatusBar": false}"#.utf8).write(to: url)
        XCTAssertEqual(try presenter.importSettings(from: url).applied, ["showStatusBar"])
        XCTAssertFalse(pending.hasChanges())
        XCTAssertFalse(store.showStatusBar)
        XCTAssertEqual(reloads, 1)
    }
}
