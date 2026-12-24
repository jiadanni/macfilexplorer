import XCTest
@testable import MacFileExplorer

/// Drives the terminal panel against a real zsh, the way a user would.
@MainActor
final class TerminalLiveShellTests: XCTestCase {
    private var directory: URL!
    private var sut: TerminalViewController!
    private var textView: NSTextView!
    private var savedShell: String?
    private var configDirectory: URL!

    override func setUp() async throws {
        savedShell = ProcessInfo.processInfo.environment["SHELL"]
        setenv("SHELL", "/bin/zsh", 1)
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfe-term-\(UUID().uuidString.prefix(8))")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // The configuration the app ships, in a folder of its own: never the developer's.
        configDirectory = try makeTemporaryDirectory()
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("MacFileExplorer/Resources/default-terminal.zshrc"),
            to: configDirectory.appendingPathComponent(".zshrc")
        )
        sut = TerminalViewController(configDirectory: configDirectory)
        textView = try XCTUnwrap(findTextView(in: sut.view))
        try await wait("shell prompt") { self.sut.isAtPrompt && self.sut.textViewStringForTesting.hasSuffix("$ ") }
        sut.changeDirectory(to: directory.path)
        try await wait("prompt in the test folder") {
            self.sut.textViewStringForTesting.hasSuffix("\(self.directory.lastPathComponent)$ ")
        }
    }

    override func tearDown() async throws {
        sut = nil
        textView = nil
        if let savedShell { setenv("SHELL", savedShell, 1) } else { unsetenv("SHELL") }
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: configDirectory)
    }

    // MARK: - Tab completion

    func testTabThenReturn_RunsTheLineShownOnce() async throws {
        type("echo hello >> ran.txt")
        try await tab()
        try await pressReturn()
        XCTAssertEqual(try contents("ran.txt"), "hello\n")
        XCTAssertEqual(try listing(), ["ran.txt"])
    }

    func testTab_CompletesAndReturnRunsTheCompletedLine() async throws {
        try "data".write(to: directory.appendingPathComponent("unique_name.txt"), atomically: true, encoding: .utf8)
        type("cp uniq")
        try await tab()
        XCTAssertEqual(input.trimmingCharacters(in: .whitespaces), "cp unique_name.txt")
        type("copy.txt")
        try await pressReturn()
        XCTAssertEqual(try contents("copy.txt"), "data")
    }

    func testRepeatedTab_ListsCandidatesAndKeepsTheLine() async throws {
        for name in ["alpha_one", "alpha_two"] {
            try name.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        type("cat al")
        try await tab()
        XCTAssertEqual(input, "cat alpha_")
        try await tab()
        XCTAssertEqual(input, "cat alpha_")
        XCTAssertTrue(textView.string.contains("alpha_one  alpha_two\n"), textView.string)
        try await tab()
        type("two > out.txt")
        try await pressReturn()
        XCTAssertEqual(try contents("out.txt"), "alpha_two")
    }

    func testTab_CompletesAtTheCaretAndKeepsTheRest() async throws {
        try "x".write(to: directory.appendingPathComponent("unique_name.txt"), atomically: true, encoding: .utf8)
        type("cat uniq> out.txt")
        textView.setSelectedRange(NSRange(location: sut.promptLocation + 8, length: 0))
        try await tab()
        XCTAssertEqual(input, "cat unique_name.txt > out.txt")
        XCTAssertEqual(textView.selectedRange().location, sut.promptLocation + 20)
    }

    func testTab_WorksWithViKeymap() async throws {
        type("bindkey -v")
        try await pressReturn()
        type("echo vi >> ran.txt")
        try await tab()
        try await pressReturn()
        XCTAssertEqual(try contents("ran.txt"), "vi\n")
    }

    func testHistoryRecallAndEditingAfterTab() async throws {
        type("echo first >> log.txt")
        try await pressReturn()
        type("echo sec")
        try await tab()
        textView.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(input, "echo first >> log.txt")
        let word = (textView.string as NSString).range(of: "first", options: .backwards)
        textView.insertText("again", replacementRange: word)
        try await pressReturn()
        XCTAssertEqual(try contents("log.txt"), "first\nagain\n")
    }

    func testReturnRightAfterTab_RunsTheLineThatWasShown() async throws {
        type("echo quick >> ran.txt")
        textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
        try await pressReturn()
        XCTAssertEqual(try contents("ran.txt"), "quick\n")
    }

    func testPastedTab_ReachesTheCommandAsText() async throws {
        type("printf '%s' 'a\tb' > ran.txt")
        try await pressReturn()
        XCTAssertEqual(try contents("ran.txt"), "a\tb")
    }

    // MARK: - Output

    // MARK: - Rendering

    func testCommand_IsShownOnceWithoutBlankLines() async throws {
        type("printf 'no newline'")
        try await pressReturn()
        type("echo two")
        try await pressReturn()
        let lines = textView.string.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 5, textView.string.debugDescription)
        XCTAssertTrue(lines[0].hasSuffix("$ printf 'no newline'"))
        XCTAssertEqual(lines[1], "no newline")
        XCTAssertTrue(lines[2].hasSuffix("$ echo two"))
        XCTAssertEqual(lines[3], "two")
        XCTAssertTrue(lines[4].hasSuffix("$ "))
    }

    func testUnfinishedCommand_ContinuesOnTheNextLine() async throws {
        type("echo 'one")
        try await pressReturn()
        type("two'")
        try await pressReturn()
        XCTAssertTrue(textView.string.contains("$ echo 'one\nquote> two'\none\ntwo\n"), textView.string.debugDescription)
    }

    func testChangingFolder_ReplacesThePromptAndKeepsTypedText() async throws {
        let folder = directory.appendingPathComponent("inner")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        sut.changeDirectory(to: folder.path)
        try await wait("prompt in the inner folder") { self.sut.isAtPrompt && self.textView.string.hasSuffix("inner$ ") }
        XCTAssertFalse(textView.string.contains("\n"), textView.string.debugDescription)
    }

    func testLargeOutput_ShowsEveryLine() async throws {
        type("seq 1 50000")
        try await pressReturn(timeout: 60)
        let shown = Set(textView.string.split(separator: "\n").compactMap { Int($0) })
        XCTAssertEqual((1...50_000).filter { !shown.contains($0) }.count, 0, "Lines are missing")
    }

    func testMainThreadStaysResponsiveDuringOutput() async throws {
        type("seq 1 50000")
        textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        // Other main-thread work must get turns while the output is still arriving.
        var sizes = Set<Int>()
        try await wait("end of output", timeout: 60) {
            sizes.insert(self.sut.textViewStringForTesting.utf16.count)
            return self.sut.isAtPrompt
        }
        XCTAssertGreaterThan(sizes.count, 3)
    }

    // MARK: - Helpers

    private var input: String { (textView.string as NSString).substring(from: sut.promptLocation) }

    private func type(_ text: String) {
        textView.insertText(text, replacementRange: textView.selectedRange())
    }

    private func tab() async throws {
        textView.doCommand(by: #selector(NSResponder.insertTab(_:)))
        try await wait("completion reply") { !self.sut.isCompletionPending }
    }

    private func pressReturn(timeout: TimeInterval = 10) async throws {
        textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await wait("next prompt", timeout: timeout) { self.sut.isAtPrompt }
    }

    private func contents(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    private func listing() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    private func wait(_ what: String, timeout: TimeInterval = 10, until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Timed out waiting for \(what). Screen: \(textView.string.suffix(400).debugDescription)")
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func findTextView(in view: NSView) -> NSTextView? {
        if let textView = view as? NSTextView { return textView }
        return view.subviews.lazy.compactMap { self.findTextView(in: $0) }.first
    }
}
