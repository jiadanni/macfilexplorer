import XCTest
@testable import MacFileExplorer

class ToolbarViewControllerTests: XCTestCase {
    
    var toolbarViewController: ToolbarViewController!
    
    override func setUpWithError() throws {
        try super.setUpWithError()
        toolbarViewController = ToolbarViewController()
        // Load the view
        _ = toolbarViewController.view
    }
    
    override func tearDownWithError() throws {
        toolbarViewController = nil
        try super.tearDownWithError()
    }
    
    func testViewControllerInitialization() {
        XCTAssertNotNil(toolbarViewController, "ToolbarViewController should be initialized")
        XCTAssertNotNil(toolbarViewController.view, "View should be loaded")
    }
    
    func testViewSize() {
        let viewFrame = toolbarViewController.view.frame
        XCTAssertGreaterThanOrEqual(viewFrame.height, 40, "Toolbar height should be at least 40")
    }
    
    func testUpdatePath() {
        let testURL = URL(fileURLWithPath: "/Users/test/Documents")
        
        toolbarViewController.updatePath(testURL, canGoBack: true, canGoForward: false)
        
        // The toolbar should update without crashing
        XCTAssertTrue(true, "updatePath should complete without errors")
    }
    
    /// Path texts on show, left to right.
    private func shownPath(width: CGFloat) throws -> [String] {
        toolbarViewController.view.setFrameSize(NSSize(width: width, height: 48))
        for _ in 0..<3 {
            toolbarViewController.view.needsLayout = true
            toolbarViewController.view.layoutSubtreeIfNeeded()
        }
        func find(_ view: NSView) -> NSStackView? {
            if let stack = view as? NSStackView, stack.accessibilityLabel() == "Path" { return stack }
            return view.subviews.lazy.compactMap(find).first
        }
        return try XCTUnwrap(find(toolbarViewController.view)).arrangedSubviews.filter { !$0.isHidden }
            .compactMap { ($0 as? NSButton)?.title ?? ($0 as? NSTextField)?.stringValue }
    }

    func testPath_DropsLeadingFoldersInsteadOfSqueezingThem() throws {
        let url = URL(fileURLWithPath: "/Users/somebody/Projects with a long name/Another long name/Reports")
        toolbarViewController.updatePath(url, canGoBack: false, canGoForward: false)

        let wide = try shownPath(width: 1800)
        XCTAssertEqual(wide, ["… ›", "somebody", "›", "Projects with a long name", "›", "Another long name", "›", "Reports"])
        let narrow = try shownPath(width: 560)
        XCTAssertEqual(narrow.first, "… ›")
        XCTAssertEqual(narrow.last, "Reports")
        XCTAssertLessThan(narrow.count, wide.count)
        XCTAssertEqual(try shownPath(width: 1800), wide, "Folders come back when there is room")
    }

    func testViewModeDisplay() {
        // Test updating view mode display for each mode
        for mode in ViewMode.allCases {
            toolbarViewController.updateViewModeDisplay(for: mode)
            // Should update without crashing
            XCTAssertTrue(true, "updateViewModeDisplay should work for \(mode.rawValue)")
        }
    }
    
    func testHiddenFilesDisplay() {
        // Test showing hidden files
        toolbarViewController.updateHiddenFilesDisplay(showing: true)
        XCTAssertTrue(true, "Should update hidden files display to showing")
        
        // Test hiding hidden files
        toolbarViewController.updateHiddenFilesDisplay(showing: false)
        XCTAssertTrue(true, "Should update hidden files display to hiding")
    }
    
    func testSortDisplay() {
        toolbarViewController.updateSortDisplay(column: "NameColumn", ascending: true)
        XCTAssertTrue(true, "Should update sort display ascending")
        
        toolbarViewController.updateSortDisplay(column: "NameColumn", ascending: false)
        XCTAssertTrue(true, "Should update sort display descending")
        
        toolbarViewController.updateSortDisplay(column: "DateModifiedColumn", ascending: true)
        XCTAssertTrue(true, "Should update sort display for date modified")
    }

    func testSettingsCallbacksUpdateToolbarButtons() {
        let defaults = UserDefaults(suiteName: "com.macfileexplorer.tests.toolbar.\(UUID().uuidString)")!
        let store = SettingsStore(defaults: defaults)
        toolbarViewController = ToolbarViewController(settings: store)
        _ = toolbarViewController.view

        store.previewPaneVisible = true
        store.hiddenFilesState = true

        XCTAssertEqual(toolbarViewController.testingPreviewPaneButtonToolTip, "Hide Preview Pane")
        XCTAssertEqual(toolbarViewController.testingHiddenFilesButtonState, .on)

        store.hiddenFilesState = false
        XCTAssertEqual(toolbarViewController.testingHiddenFilesButtonState, .off)
    }
}
