import XCTest
@testable import MacFileExplorer

final class TerminalVisibilityCoordinatorTests: XCTestCase {
    private final class DelegateSpy: TerminalVisibilityDelegate {
        var changes: [Bool] = []
        func terminalVisibilityDidChange(isVisible: Bool) { changes.append(isVisible) }
    }

    func testRequestedDirectory_IsUsedOnlyOnce() {
        let sut = TerminalVisibilityCoordinator(settingsStore: MockSettingsStore())
        sut.setVisibility(true, at: URL(fileURLWithPath: "/tmp/requested"))
        XCTAssertEqual(sut.takeRequestedDirectory()?.path, "/tmp/requested")
        sut.toggleTerminal()
        sut.toggleTerminal()
        XCTAssertNil(sut.takeRequestedDirectory(), "A later toggle must follow the active tab")
    }

    func testVisibility_IsPersistedAndReportedOncePerChange() {
        let settings = MockSettingsStore()
        settings.terminalIsVisible = false
        let sut = TerminalVisibilityCoordinator(settingsStore: settings)
        let spy = DelegateSpy()
        sut.delegate = spy
        sut.setVisibility(true)
        sut.setVisibility(true)
        XCTAssertTrue(settings.terminalIsVisible)
        XCTAssertEqual(spy.changes, [true])
    }
}
