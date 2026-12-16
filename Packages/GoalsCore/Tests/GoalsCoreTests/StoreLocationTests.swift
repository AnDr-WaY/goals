import XCTest
@testable import GoalsCore

/// StoreLocation resolution under S1 (2026-12-16): in the unentitled test
/// process `shared` is the widget-container location; every branch of the
/// resolution order is covered through the injected probes
/// (`resolveShared`) and the pure path builder — no test here resolves
/// `shared.directoryURL` or otherwise writes to the real ~/Library.
/// (The pre-S1 appGroup-relative-fallback test created a directory under
/// the real ~/Library/Application Support and cleaned up after itself; it
/// was replaced — the joining it exercised is `resolved(base:directory:)`,
/// covered below with temp homes and absolute paths.)
final class StoreLocationTests: XCTestCase {

    func testSharedIsWidgetContainerInUnentitledTestProcess() {
        // Test runner has neither the App Group entitlement nor app-sandbox:
        // branch (3) — the widget container by convention (the host-app case).
        XCTAssertEqual(StoreLocation.widgetBundleID, "com.andrway.goals.widget")
        XCTAssertEqual(
            StoreLocation.shared,
            .widgetContainer(bundleID: "com.andrway.goals.widget", directory: "Goals")
        )
        XCTAssertEqual(StoreLocation.appGroupID, "group.com.andrway.goals")
        XCTAssertEqual(StoreLocation.directoryName, "Goals")
        // Deliberately no StoreLocation.shared.directoryURL access: it would
        // create (write to) the real ~/Library/Containers/.../Goals.
    }

    func testResolveSharedOrderWithInjectedProbes() {
        // (1) App Group entitlement wins over everything.
        XCTAssertEqual(
            StoreLocation.resolveShared(hasAppGroupEntitlement: true, hasAppSandboxEntitlement: true),
            .appGroup(groupID: "group.com.andrway.goals", directory: "Goals")
        )
        XCTAssertEqual(
            StoreLocation.resolveShared(hasAppGroupEntitlement: true, hasAppSandboxEntitlement: false),
            .appGroup(groupID: "group.com.andrway.goals", directory: "Goals")
        )
        // (2) Sandboxed process (the widget): own Application Support, which
        // inside its sandbox IS its container — no host-side path needed.
        XCTAssertEqual(
            StoreLocation.resolveShared(hasAppGroupEntitlement: false, hasAppSandboxEntitlement: true),
            .applicationSupport(directory: "Goals")
        )
        // (3) Non-sandboxed host app: widget container by convention.
        XCTAssertEqual(
            StoreLocation.resolveShared(hasAppGroupEntitlement: false, hasAppSandboxEntitlement: false),
            .widgetContainer(bundleID: "com.andrway.goals.widget", directory: "Goals")
        )
    }

    func testWidgetContainerPathWithTempHome() {
        let temp = T.makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }
        let url = StoreLocation.widgetContainerDirectoryURL(
            homeDirectory: temp,
            bundleID: StoreLocation.widgetBundleID,
            directory: "Goals"
        )
        XCTAssertEqual(
            url.path,
            temp.path + "/Library/Containers/com.andrway.goals.widget/Data/Library/Application Support/Goals"
        )
        // Pure builder: must not create anything on disk.
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testWidgetContainerHonoursAbsoluteDirectory() {
        let temp = T.makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }
        let other = T.makeTempDir()
        defer { try? FileManager.default.removeItem(at: other) }
        let url = StoreLocation.widgetContainerDirectoryURL(
            homeDirectory: temp,
            bundleID: StoreLocation.widgetBundleID,
            directory: other.path
        )
        XCTAssertEqual(url.path, other.path)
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

    func testDirectoryURLCreatesIntermediateDirectories() {
        let temp = T.makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }
        let nested = temp.appendingPathComponent("deep/deeper", isDirectory: true)
        let location = StoreLocation.applicationSupport(directory: nested.path)
        _ = location.directoryURL
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.path))
    }
}