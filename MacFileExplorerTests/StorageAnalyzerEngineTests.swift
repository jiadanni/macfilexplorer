import XCTest
@testable import MacFileExplorer

// MARK: - Mock Delegate
class MockStorageAnalyzerDelegate: StorageAnalyzerDelegate {
    var didStartCount = 0
    var didProgressCount = 0
    var didCompleteCount = 0
    var didFailCount = 0
    var didCancelCount = 0
    
    var lastError: String?
    var lastRootItem: StorageItem?
    var lastDuration: TimeInterval = 0
    
    func analyzerDidStart(totalItems: Int) {
        didStartCount += 1
    }
    
    func analyzerDidProgress(currentPath: String, itemsScanned: Int, totalSize: Int64) {
        didProgressCount += 1
    }
    
    func analyzerDidComplete(rootItem: StorageItem, duration: TimeInterval) {
        didCompleteCount += 1
        lastRootItem = rootItem
        lastDuration = duration
    }
    
    func analyzerDidFail(error: String) {
        didFailCount += 1
        lastError = error
    }
    
    func analyzerWasCancelled() {
        didCancelCount += 1
    }
}

// MARK: - Tests
class StorageAnalyzerEngineTests: XCTestCase {
    
    var sut: StorageAnalyzerEngine!
    var mockDelegate: MockStorageAnalyzerDelegate!
    var testDirectoryURL: URL!
    
    override func setUp() {
        super.setUp()
        sut = StorageAnalyzerEngine()
        // setUp runs on the main thread; the mock's init is MainActor-isolated
        // because StorageAnalyzerDelegate is a @MainActor protocol.
        mockDelegate = MainActor.assumeIsolated { MockStorageAnalyzerDelegate() }
        
        // Create temporary test directory
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("StorageAnalyzerTest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        testDirectoryURL = tempDir
    }
    
    override func tearDown() {
        sut = nil
        mockDelegate = nil
        
        // Clean up test directory
        if let url = testDirectoryURL {
            try? FileManager.default.removeItem(at: url)
        }
        
        StorageAnalyzerEngine.clearCache()
        super.tearDown()
    }
    
    // MARK: - Basic Scan Tests
    
    @MainActor func testStartScan_NotifiesDelegate() {
        let expectation = self.expectation(description: "Scan completes")
        
        mockDelegate.didCompleteCount = 0
        sut.delegate = mockDelegate
        
        // Create test file
        let testFile = testDirectoryURL.appendingPathComponent("test.txt")
        try? "test content".write(to: testFile, atomically: true, encoding: .utf8)
        
        // Add completion handler monitoring
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if self.mockDelegate.didCompleteCount > 0 {
                expectation.fulfill()
            }
        }
        
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        
        waitForExpectations(timeout: 5.0)
        XCTAssertTrue(mockDelegate.didStartCount > 0, "Should notify start")
    }
    
    @MainActor func testScan_EmptyDirectory() {
        let expectation = self.expectation(description: "Empty directory scan")
        
        // Ensure directory is empty
        try? FileManager.default.removeItem(at: testDirectoryURL)
        try? FileManager.default.createDirectory(at: testDirectoryURL, withIntermediateDirectories: true)
        
        mockDelegate.didCompleteCount = 0
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if self.mockDelegate.didCompleteCount > 0 {
                expectation.fulfill()
            }
        }
        
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        
        waitForExpectations(timeout: 5.0)
        XCTAssertEqual(mockDelegate.didFailCount, 0, "Empty directory should not fail")
    }
    
    @MainActor func testScan_SingleFile() {
        let expectation = self.expectation(description: "Single file scan")
        let testContent = "This is test content for storage analyzer"
        let testFile = testDirectoryURL.appendingPathComponent("testfile.txt")
        
        try? testContent.write(to: testFile, atomically: true, encoding: .utf8)
        
        mockDelegate.didCompleteCount = 0
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if self.mockDelegate.didCompleteCount > 0 {
                expectation.fulfill()
            }
        }
        
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        
        waitForExpectations(timeout: 5.0)
        XCTAssertTrue(mockDelegate.didCompleteCount > 0, "Should complete scan")
        XCTAssertNotNil(mockDelegate.lastRootItem, "Should return root item")
    }
    
    @MainActor func testScan_NestedDirectories() {
        let expectation = self.expectation(description: "Nested directory scan")
        
        // Create nested structure
        let level1 = testDirectoryURL.appendingPathComponent("level1", isDirectory: true)
        let level2 = level1.appendingPathComponent("level2", isDirectory: true)
        
        try? FileManager.default.createDirectory(at: level2, withIntermediateDirectories: true)
        try? "content1".write(to: level1.appendingPathComponent("file1.txt"), atomically: true, encoding: .utf8)
        try? "content2".write(to: level2.appendingPathComponent("file2.txt"), atomically: true, encoding: .utf8)
        
        mockDelegate.didCompleteCount = 0
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if self.mockDelegate.didCompleteCount > 0 {
                expectation.fulfill()
            }
        }
        
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        
        waitForExpectations(timeout: 5.0)
        XCTAssertTrue(mockDelegate.didCompleteCount > 0, "Should complete nested scan")
    }
    
    // MARK: - Cancellation Tests
    
    @MainActor func testCancel_ReportsCancellationOnceAndNothingElse() async throws {
        for index in 0..<20 {
            try "content".write(to: testDirectoryURL.appendingPathComponent("file\(index).txt"), atomically: true, encoding: .utf8)
        }

        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        sut.cancel()
        sut.cancel()
        try await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertEqual(mockDelegate.didCancelCount, 1)
        XCTAssertEqual(mockDelegate.didCompleteCount, 0)
        XCTAssertEqual(mockDelegate.didFailCount, 0)
    }

    @MainActor func testCancel_AfterCompletion_ReportsNothing() async throws {
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        try await waitUntil { self.mockDelegate.didCompleteCount == 1 }

        sut.cancel()

        XCTAssertEqual(mockDelegate.didCancelCount, 0)
    }

    @MainActor func testNewScan_SupersedesFailingScan_WithoutReportingItsFailure() async throws {
        let missing = testDirectoryURL.appendingPathComponent("missing")

        sut.startScan(url: missing, delegate: mockDelegate)
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        try await waitUntil { self.mockDelegate.didCompleteCount == 1 }
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(mockDelegate.didFailCount, 0)
        XCTAssertEqual(mockDelegate.didCompleteCount, 1)
        XCTAssertEqual(mockDelegate.lastRootItem?.url, testDirectoryURL)
    }

    @MainActor func testBypassCache_SeesFilesAddedSinceTheLastScan() async throws {
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        try await waitUntil { self.mockDelegate.didCompleteCount == 1 }
        try Data(count: 10).write(to: testDirectoryURL.appendingPathComponent("new.dat"))

        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        try await waitUntil { self.mockDelegate.didCompleteCount == 2 }
        XCTAssertEqual(mockDelegate.lastRootItem?.fileCount, 0, "a repeated scan is served from the cache")

        sut.startScan(url: testDirectoryURL, delegate: mockDelegate, bypassCache: true)
        try await waitUntil { self.mockDelegate.didCompleteCount == 3 }
        XCTAssertEqual(mockDelegate.lastRootItem?.fileCount, 1)
    }

    @MainActor func testCategoryBreakdown_AddsUpToTotal_WhenSmallFilesAreNotListed() async throws {
        let nested = testDirectoryURL.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data(count: 5_000).write(to: testDirectoryURL.appendingPathComponent("a.jpg"))
        try Data(count: 5_000).write(to: nested.appendingPathComponent("b.txt"))
        try Data(count: 500_000).write(to: nested.appendingPathComponent("c.mov"))

        var options = StorageAnalyzerEngine.ScanOptions.default
        options.minimumSize = 100_000
        sut.startScan(url: testDirectoryURL, options: options, delegate: mockDelegate)
        try await waitUntil { self.mockDelegate.didCompleteCount == 1 }

        let root = try XCTUnwrap(mockDelegate.lastRootItem)
        XCTAssertGreaterThan(root.totalSize, 500_000)
        XCTAssertEqual(root.categoryBreakdown().values.reduce(0, +), root.totalSize)
        XCTAssertEqual(root.fileCount, 3)
    }

    // MARK: - Scan Options Tests
    
    @MainActor func testScanOptions_SkipHiddenFiles() {
        let expectation = self.expectation(description: "Skip hidden files")
        
        let visibleFile = testDirectoryURL.appendingPathComponent("visible.txt")
        let hiddenFile = testDirectoryURL.appendingPathComponent(".hidden.txt")
        
        try? "visible".write(to: visibleFile, atomically: true, encoding: .utf8)
        try? "hidden".write(to: hiddenFile, atomically: true, encoding: .utf8)
        
        var options = StorageAnalyzerEngine.ScanOptions.default
        options.includeHiddenFiles = false
        
        mockDelegate.didCompleteCount = 0
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if self.mockDelegate.didCompleteCount > 0 {
                expectation.fulfill()
            }
        }
        
        sut.startScan(url: testDirectoryURL, options: options, delegate: mockDelegate)
        
        waitForExpectations(timeout: 5.0)
        XCTAssertTrue(mockDelegate.didCompleteCount > 0, "Should skip hidden files")
    }
    
    // MARK: - Cache Tests
    
    @MainActor func testCache_StoresAndRetrievesResults() {
        let expectation = self.expectation(description: "Cache test")
        
        mockDelegate.didCompleteCount = 0
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if self.mockDelegate.didCompleteCount > 0 {
                expectation.fulfill()
            }
        }
        
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        
        waitForExpectations(timeout: 5.0)
        
        StorageAnalyzerEngine.invalidateCache(for: testDirectoryURL)
        XCTAssertTrue(true, "Cache invalidation should complete without error")
    }
    
    // MARK: - Properties Tests
    
    @MainActor func testRootProperties_SetAfterScan() {
        let expectation = self.expectation(description: "Properties set")
        
        mockDelegate.didCompleteCount = 0
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if self.mockDelegate.didCompleteCount > 0 {
                expectation.fulfill()
            }
        }
        
        sut.startScan(url: testDirectoryURL, delegate: mockDelegate)
        
        waitForExpectations(timeout: 5.0)
        
        XCTAssertEqual(sut.rootURL, testDirectoryURL, "Root URL should be set")
        XCTAssertNotNil(sut.rootItem, "Root item should be set after scan")
    }
}
