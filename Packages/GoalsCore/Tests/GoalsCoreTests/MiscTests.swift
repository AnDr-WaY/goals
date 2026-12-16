import XCTest
import GoalsCore

/// WidgetReloader kind/no-crash and DeepLink literals.
final class MiscTests: XCTestCase {

    func testWidgetReloaderKind() {
        XCTAssertEqual(WidgetReloader.kind, "GoalsWidget")
    }

    func testWidgetReloaderReloadAllDoesNotCrash() {
        // Calling from the test process (main thread here) must be a safe no-op.
        WidgetReloader.reloadAll()
        // Also from a background queue: dispatched to main async, still non-blocking.
        let exp = expectation(description: "background reload dispatched")
        DispatchQueue.global().async {
            WidgetReloader.reloadAll()
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5)
    }

    func testDeepLinks() {
        XCTAssertEqual(DeepLink.scheme, "goals")
        XCTAssertEqual(DeepLink.editor.absoluteString, "goals://editor")
        XCTAssertEqual(DeepLink.add.absoluteString, "goals://add")
    }
}