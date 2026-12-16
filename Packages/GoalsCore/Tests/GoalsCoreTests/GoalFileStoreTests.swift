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

    // MARK: - Quarantine of an undecodable file

    /// A write that follows a corrupt load must not destroy the undecodable
    /// bytes: mutate() copies them to goals.json.corrupt-<stamp> first.
    func testMutateOverCorruptFileKeepsRecoverableCopy() throws {
        let corrupt = Data(#"{"schemaVersion":1,"goals":[{"text":"recover me""#.utf8)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try corrupt.write(to: store.fileURL)
        XCTAssertEqual(store.load(), GoalList.empty)
        guard case .corrupt = store.lastLoadFailure else { return XCTFail("expected .corrupt") }

        _ = try store.mutate { $0.add(text: "New", calendar: T.moscow, now: T.now) }

        XCTAssertEqual(store.load().goals.map(\.text), ["New"])
        XCTAssertNil(store.lastLoadFailure)
        let copies = quarantineCopies()
        XCTAssertEqual(copies.count, 1)
        let copy = try XCTUnwrap(copies.first, "expected one goals.json.corrupt-* copy")
        XCTAssertEqual(try Data(contentsOf: copy), corrupt)
    }

    /// save() after a corrupt load quarantines exactly once; a second save
    /// without an intervening failed load adds no copy.
    func testSaveAfterCorruptLoadQuarantinesExactlyOnce() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: store.fileURL)
        _ = store.load()
        try store.save(GoalList.empty)
        XCTAssertEqual(quarantineCopies().count, 1)
        try store.save(GoalList.empty)
        XCTAssertEqual(quarantineCopies().count, 1)
    }

    /// Two corruption cycles (possibly within the same second) leave two
    /// distinct copies, each with its own bytes.
    func testQuarantineCopiesDoNotCollide() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let first = Data("first corrupt".utf8)
        let second = Data("second corrupt payload".utf8)
        for bytes in [first, second] {
            try bytes.write(to: store.fileURL)
            _ = store.load()
            _ = try store.mutate { $0.add(text: "x", calendar: T.moscow, now: T.now) }
        }
        let copies = quarantineCopies()
        XCTAssertEqual(copies.count, 2)
        XCTAssertEqual(Set(copies.compactMap { try? Data(contentsOf: $0) }), Set([first, second]))
    }

    /// First-run create and normal saves copy nothing: exactly goals.json
    /// and its lock file.
    func testNoQuarantineCopyForMissingOrHealthyFile() throws {
        _ = try store.mutate { $0.add(text: "First", calendar: T.moscow, now: T.now) }
        _ = try store.mutate { $0.add(text: "Second", calendar: T.moscow, now: T.now) }
        try store.save(store.load())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: tempDir.path).sorted(), ["goals.json", "goals.json.lock"])
    }

    /// A throwing body leaves a corrupt file exactly as it was: no copy, no write.
    func testThrowingBodyDoesNotTouchCorruptFile() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let corrupt = Data("garbage".utf8)
        try corrupt.write(to: store.fileURL)
        XCTAssertThrowsError(try store.mutate { (list: inout GoalList) -> Void in throw BodyError.boom })
        XCTAssertTrue(quarantineCopies().isEmpty)
        XCTAssertEqual(try Data(contentsOf: store.fileURL), corrupt)
    }

    /// goals.json.corrupt-* files in the test directory, by name.
    private func quarantineCopies() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("goals.json.corrupt-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: - Timestamp precision

    /// Timestamps keep millisecond precision across a reload, so the ordering
    /// queries (ties on createdAt/updatedAt) do not reorder same-second goals
    /// after the file round-trips.
    func testSaveLoadKeepsSubSecondTimestampsAndOrdering() throws {
        var list = GoalList.empty
        let base = T.date(T.moscow, 2026, 12, 16, 12)
        list.add(text: "older", calendar: T.moscow, now: base.addingTimeInterval(0.4))
        list.add(text: "newer", calendar: T.moscow, now: base.addingTimeInterval(0.9))
        let doneOlder = list.add(text: "done older", calendar: T.moscow, now: base)
        let doneNewer = list.add(text: "done newer", calendar: T.moscow, now: base)
        list.setDone(true, id: doneOlder.id, now: base.addingTimeInterval(2.0))
        list.setDone(true, id: doneNewer.id, now: base.addingTimeInterval(2.3))
        XCTAssertEqual(GoalQueries.active(list.goals).map(\.text), ["newer", "older"])
        XCTAssertEqual(GoalQueries.completed(list.goals).map(\.text), ["done newer", "done older"])

        try store.save(list)
        let reloaded = store.load()
        XCTAssertEqual(GoalQueries.active(reloaded.goals).map(\.text), ["newer", "older"])
        XCTAssertEqual(GoalQueries.completed(reloaded.goals).map(\.text), ["done newer", "done older"])
        XCTAssertLessThan(abs((reloaded.goals[0].createdAt).timeIntervalSince(base.addingTimeInterval(0.4))), 0.001)
    }

    /// Written dates are ISO-8601 with milliseconds and still decode with
    /// the plain .iso8601 strategy; whole-second files from earlier builds load unchanged.
    func testWrittenDatesAreISO8601WithMilliseconds() throws {
        var list = GoalList.empty
        let stamp = T.date(T.moscow, 2026, 12, 16, 12).addingTimeInterval(0.25)
        list.add(text: "Stamped", calendar: T.moscow, now: stamp)
        try store.save(list)

        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertTrue(text.contains("\"createdAt\" : \"2026-12-16T09:00:00.250Z\""), text)
        let plain = JSONDecoder()
        plain.dateDecodingStrategy = .iso8601
        let decoded = try plain.decode(GoalList.self, from: Data(text.utf8))
        XCTAssertLessThan(abs((decoded.goals.first?.createdAt ?? .distantPast).timeIntervalSince(stamp)), 0.001)

        let legacy = Data(#"{"schemaVersion":1,"updatedAt":"2026-12-16T09:00:00Z","goals":[{"id":"11111111-2222-3333-4444-555555555555","text":"Legacy","dueDate":"2026-12-20T00:00:00Z","isDone":false,"createdAt":"2026-12-16T09:00:00Z","updatedAt":"2026-12-16T09:00:00Z"}]}"#.utf8)
        try legacy.write(to: store.fileURL)
        XCTAssertEqual(store.load().goals.map(\.text), ["Legacy"])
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