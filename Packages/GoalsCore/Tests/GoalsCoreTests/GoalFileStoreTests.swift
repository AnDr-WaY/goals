import XCTest
import GoalsCore

/// GoalFileStore persistence, failure recording, locking files, and concurrency. Always uses a temp directory.
final class GoalFileStoreTests: XCTestCase {

    private var tempDir: URL!
    private var store: GoalFileStore!

    /// Error thrown by mutate bodies in tests.
    enum BodyError: Error, Equatable { case boom }

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = T.makeTempDir()
        store = GoalFileStore(location: .applicationSupport(directory: tempDir.path))
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        tempDir = nil
        store = nil
        try super.tearDownWithError()
    }

    /// Absolute-path locations must be honoured as-is.
    func testFileURLIsInsideTempDirectory() {
        XCTAssertEqual(store.fileURL.path, tempDir.path + "/goals.json")
    }

    func testSaveLoadRoundTrip() throws {
        var list = GoalList.empty
        // Whole-second dates only: ISO-8601 encoding carries second precision.
        list.add(text: "Alpha", dueDate: T.date(T.moscow, 2026, 12, 20), calendar: T.moscow, now: T.now)
        let second = list.add(text: "Beta", calendar: T.moscow, now: T.date(T.moscow, 2026, 12, 16, 13))
        list.setDone(true, id: second.id, now: T.date(T.moscow, 2026, 12, 16, 14))

        try store.save(list)
        let reloaded = store.load()
        XCTAssertEqual(reloaded, list)
        XCTAssertNil(store.lastLoadFailure)
    }

    func testMissingFileYieldsEmptyAndMissingFailure() {
        let loaded = store.load()
        XCTAssertEqual(loaded, GoalList.empty)
        XCTAssertEqual(store.lastLoadFailure, GoalLoadFailure.missing)
    }

    func testCorruptFileYieldsEmptyAndCorruptFailure() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try Data("this is not json".utf8).write(to: store.fileURL)
        let loaded = store.load()
        XCTAssertEqual(loaded, GoalList.empty)
        guard case let .corrupt(description) = store.lastLoadFailure else {
            return XCTFail("expected .corrupt, got \(String(describing: store.lastLoadFailure))")
        }
        XCTAssertFalse(description.isEmpty)
        // A subsequent successful load clears the failure.
        try store.save(GoalList.empty)
        _ = store.load()
        XCTAssertNil(store.lastLoadFailure)
    }

    func testSaveDoesNotChangeLastLoadFailure() throws {
        _ = store.load()
        XCTAssertEqual(store.lastLoadFailure, GoalLoadFailure.missing)
        try store.save(GoalList.empty)
        XCTAssertEqual(store.lastLoadFailure, GoalLoadFailure.missing)
        _ = store.load()
        XCTAssertNil(store.lastLoadFailure)
    }

    func testDirectoryIsAutoCreated() throws {
        let nested = tempDir.appendingPathComponent("a/b/c", isDirectory: true)
        let nestedStore = GoalFileStore(location: .applicationSupport(directory: nested.path))
        var list = GoalList.empty
        list.add(text: "Deep", calendar: T.moscow, now: T.now)
        try nestedStore.save(list)
        XCTAssertTrue(FileManager.default.fileExists(atPath: nestedStore.fileURL.path))
        XCTAssertEqual(nestedStore.load().goals.map { $0.text }, ["Deep"])
    }

    func testNoLeftoverTempFilesAndLockFileExists() throws {
        var list = GoalList.empty
        list.add(text: "Alpha", calendar: T.moscow, now: T.now)
        try store.save(list)
        try store.save(list)
        let entries = try FileManager.default.contentsOfDirectory(atPath: tempDir.path).sorted()
        XCTAssertEqual(entries, ["goals.json", "goals.json.lock"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path + ".lock"))
    }

    func testMutateAppliesBodyAndPersists() throws {
        let returned = try store.mutate { list -> Int in
            list.add(text: "Via mutate", dueDate: T.date(T.moscow, 2026, 12, 20, 9), calendar: T.moscow, now: T.now)
            return list.goals.count
        }
        XCTAssertEqual(returned, 1)
        // A fresh instance on the same location sees the persisted change.
        let fresh = GoalFileStore(location: .applicationSupport(directory: tempDir.path))
        let loaded = fresh.load()
        XCTAssertEqual(loaded.goals.count, 1)
        XCTAssertEqual(loaded.goals.first?.text, "Via mutate")
        XCTAssertEqual(loaded.goals.first?.dueDate, T.date(T.moscow, 2026, 12, 20, 0))
    }

    func testMutateThrowingBodyLeavesFileUntouched() throws {
        var list = GoalList.empty
        list.add(text: "Original", calendar: T.moscow, now: T.now)
        try store.save(list)
        let bytesBefore = try Data(contentsOf: store.fileURL)

        XCTAssertThrowsError(try store.mutate { (list: inout GoalList) -> Void in
            list.add(text: "Must not persist", calendar: T.moscow, now: T.now)
            throw BodyError.boom
        }) { error in
            XCTAssertEqual(error as? BodyError, BodyError.boom)
        }
        let bytesAfter = try Data(contentsOf: store.fileURL)
        XCTAssertEqual(bytesAfter, bytesBefore)
        XCTAssertEqual(store.load().goals.map { $0.text }, ["Original"])
    }

    func testConcurrentMutationsFromTwoThreadsYieldExactly100Goals() {
        let counter = Counter()
        DispatchQueue.concurrentPerform(iterations: 2) { threadIndex in
            for i in 0..<50 {
                do {
                    _ = try store.mutate { (list: inout GoalList) -> Void in
                        list.add(
                            text: "t\(threadIndex)-\(i)",
                            calendar: T.moscow,
                            now: T.date(T.moscow, 2026, 12, 16, 12, 0, i % 60)
                        )
                    }
                } catch {
                    counter.increment()
                }
            }
        }
        XCTAssertEqual(counter.value, 0)
        let loaded = store.load()
        XCTAssertEqual(loaded.goals.count, 100)
        XCTAssertEqual(Set(loaded.goals.map { $0.text }).count, 100)
    }

    func testUnwritableLocationThrowsWriteFailed() throws {
        // A regular file where a directory is needed: creation must fail even for privileged users.
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let blocker = tempDir.appendingPathComponent("blocker-file")
        try Data("x".utf8).write(to: blocker)
        let badStore = GoalFileStore(location: .applicationSupport(directory: blocker.path + "/Goals"))

        XCTAssertThrowsError(try badStore.save(GoalList.empty)) { error in
            guard let storeError = error as? GoalStoreError, case .writeFailed = storeError else {
                return XCTFail("expected GoalStoreError.writeFailed, got \(error)")
            }
        }
        XCTAssertThrowsError(try badStore.mutate { _ in }) { error in
            guard let storeError = error as? GoalStoreError, case .writeFailed = storeError else {
                return XCTFail("expected GoalStoreError.writeFailed, got \(error)")
            }
        }
    }

    /// Protocol-level mutate: a store that only implements load/save gets
    /// mutate from the protocol default (load -> body -> save); a throwing
    /// body propagates and saves nothing.
    func testProtocolDefaultMutateLoadBodySave() throws {
        let spy = InMemoryStore()
        let store: any GoalStoring = spy
        let returned = try store.mutate { list -> Int in
            list.add(text: "Via protocol", calendar: T.moscow, now: T.now)
            return list.goals.count
        }
        XCTAssertEqual(returned, 1)
        XCTAssertEqual(spy.stored.goals.map { $0.text }, ["Via protocol"])
        XCTAssertEqual(spy.saveCount, 1)

        XCTAssertThrowsError(try store.mutate { (list: inout GoalList) -> Void in
            list.add(text: "Must not persist", calendar: T.moscow, now: T.now)
            throw BodyError.boom
        }) { error in
            XCTAssertEqual(error as? BodyError, BodyError.boom)
        }
        XCTAssertEqual(spy.stored.goals.map { $0.text }, ["Via protocol"])
        XCTAssertEqual(spy.saveCount, 1)
    }

    /// In-memory GoalStoring spy: exercises the protocol-default mutate.
    private final class InMemoryStore: GoalStoring, @unchecked Sendable {
        private let lock = NSLock()
        private var _stored = GoalList.empty
        private var _saveCount = 0
        var stored: GoalList { lock.lock(); defer { lock.unlock() }; return _stored }
        var saveCount: Int { lock.lock(); defer { lock.unlock() }; return _saveCount }
        func load() -> GoalList { stored }
        func save(_ list: GoalList) throws {
            lock.lock(); defer { lock.unlock() }
            _stored = list
            _saveCount += 1
        }
    }

    /// Tiny lock-protected failure counter for the concurrency test.
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var failures = 0
        var value: Int {
            lock.lock()
            defer { lock.unlock() }
            return failures
        }
        func increment() {
            lock.lock()
            failures += 1
            lock.unlock()
        }
    }
}