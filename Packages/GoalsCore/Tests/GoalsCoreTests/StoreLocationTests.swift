import XCTest
import GoalsCore

/// StoreLocation resolution: shared fallback in the test process, absolute-path honouring, appGroup fallback.
final class StoreLocationTests: XCTestCase {

    func testSharedIsApplicationSupportGoalsInTestProcess() {
        // The test runner has no App Group entitlement/container, so shared must fall back.
        XCTAssertEqual(StoreLocation.shared, .applicationSupport(directory: "Goals"))
        XCTAssertEqual(StoreLocation.appGroupID, "group.com.andrway.goals")
        XCTAssertEqual(StoreLocation.directoryName, "Goals")
        let url = StoreLocation.shared.directoryURL
        XCTAssertTrue(
            url.path.hasSuffix("Library/Application Support/Goals"),
            "unexpected shared directoryURL: \(url.path)"
        )
    }

    func testApplicationSupportHonoursAbsoluteDirectory() {
        let temp = T.makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }
        let location = StoreLocation.applicationSupport(directory: temp.path)
        XCTAssertEqual(location.directoryURL.path, temp.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temp.path))
    }

    func testAppGroupFallsBackWhenContainerUnavailable() {
        let temp = T.makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }
        // A group id with no container in this process: falls back to Application Support resolution,
        // which here honours the absolute directory without touching the real Library.
        let location = StoreLocation.appGroup(groupID: "group.invalid.goals-core-tests", directory: temp.path)
        XCTAssertEqual(location.directoryURL.path, temp.path)
    }

    func testAppGroupRelativeDirectoryFallsBackToApplicationSupport() {
        // A group id this process is not entitled to: directoryURL must resolve under
        // Application Support (verified behaviour on macOS, where containerURL alone
        // returns a formula URL even unentitled). Clean up the created directory.
        let name = "GoalsCoreFallback-\(UUID().uuidString)"
        let location = StoreLocation.appGroup(groupID: "group.invalid.goals-core-tests", directory: name)
        let url = location.directoryURL
        XCTAssertTrue(
            url.path.hasSuffix("Library/Application Support/\(name)"),
            "unexpected fallback directoryURL: \(url.path)"
        )
        try? FileManager.default.removeItem(at: url)
    }

    func testDirectoryURLCreatesIntermediateDirectories() {
        let temp = T.makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }
        let nested = temp.appendingPathComponent("deep/deeper", isDirectory: true)
        let location = StoreLocation.applicationSupport(directory: nested.path)
        _ = location.directoryURL
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.path))
    }
}