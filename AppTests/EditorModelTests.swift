import XCTest
import GoalsCore
@testable import Goals

private final class Clock: @unchecked Sendable {
    var current: Date
    init(_ date: Date) { current = date }
    func advance(_ s: TimeInterval) { current = current.addingTimeInterval(s) }
}

/// GoalStoring wrapper: counts mutate calls (debounce proof) and can simulate write failures.
private final class ProbeStore: GoalStoring, @unchecked Sendable {
    let inner: GoalFileStore
    private(set) var mutateCalls = 0
    var failWrites = false
    init(_ inner: GoalFileStore) { self.inner = inner }
    var lastLoadFailure: GoalLoadFailure? { inner.lastLoadFailure }
    func load() -> GoalList { inner.load() }
    func save(_ list: GoalList) throws {
        if failWrites { throw GoalStoreError.writeFailed("simulated write failure") }
        try inner.save(list)
    }
    func mutate<T>(_ body: (inout GoalList) throws -> T) throws -> T {
        mutateCalls += 1
        if failWrites { throw GoalStoreError.writeFailed("simulated write failure") }
        return try inner.mutate(body)
    }
}

/// Reload-injection counter: EditorModel(reloadAction:) calls increment it
/// instead of touching WidgetKit.
private final class ReloadCounter: @unchecked Sendable {
    private(set) var count = 0
    func increment() { count += 1 }
}

@MainActor
final class EditorModelTests: XCTestCase {
    private var dir: URL!
    private var probe: ProbeStore!
    private var store: GoalFileStore { probe.inner }
    /// Second GoalFileStore over the same file: the widget process' view of the store.
    private var widgetStore: GoalFileStore!
    private var clock: Clock!
    private var model: EditorModel!
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        let root = ProcessInfo.processInfo.environment["PROBE_TMP"] ?? NSTemporaryDirectory()
        dir = URL(fileURLWithPath: root, isDirectory: true)
            .appendingPathComponent("probe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let location = StoreLocation.applicationSupport(directory: dir.path)
        probe = ProbeStore(GoalFileStore(location: location))
        widgetStore = GoalFileStore(location: location)
        let clock = Clock(base)
        self.clock = clock
        model = EditorModel(store: probe, reloadWidgets: false, saveDelay: .milliseconds(40), now: { clock.current })
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - Fixtures

    private func goal(_ text: String, due: Date? = nil, done: Bool = false, created: TimeInterval = 0) -> Goal {
        Goal(text: text, dueDate: due, isDone: done,
             createdAt: base.addingTimeInterval(created), updatedAt: base.addingTimeInterval(created))
    }
    private func seed(_ goals: [Goal]) throws {
        try store.save(GoalList(goals: goals, updatedAt: clock.current))
    }
    private func row(_ id: UUID) -> EditorModel.Row? { model.rows.first { $0.id == id } }
    private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

    // MARK: - Merge safety vs widget toggles

    func test01_editorUpsertAndWidgetToggleOfOtherGoalBothSurvive() throws {
        let a = goal("A", created: 1), b = goal("B", created: 2)
        try seed([a, b]); model.load()
        model.setText("A edited", for: a.id)
        // widget toggles B before the editor's debounced flush
        try widgetStore.mutate { $0.toggleDone(id: b.id, now: self.clock.current) }
        model.commitNow()
        let stored = store.load()
        XCTAssertEqual(stored[a.id]?.text, "A edited")
        XCTAssertEqual(stored[a.id]?.isDone, false)
        XCTAssertEqual(stored[b.id]?.isDone, true)
        XCTAssertEqual(stored.goals.count, 2)
        XCTAssertEqual(model.activeRows.map(\.id), [a.id])
        XCTAssertEqual(model.completedRows.map(\.id), [b.id])
    }

    func test02_upsertPreservesWidgetToggleOfSameGoal() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setText("A edited", for: a.id)
        try widgetStore.mutate { $0.toggleDone(id: a.id, now: self.clock.current) }
        model.commitNow()
        let stored = store.load()[a.id]
        XCTAssertEqual(stored?.text, "A edited")
        XCTAssertEqual(stored?.isDone, true)          // widget's toggle is not overwritten by the text upsert
        XCTAssertEqual(model.completedRows.map(\.id), [a.id])
        XCTAssertEqual(model.completedRows.first?.text, "A edited")
    }

    func test03_editorExplicitToggleWinsOverWidgetToggle() throws {
        let a = goal("A", done: true)
        try seed([a]); model.load()
        model.toggleDone(id: a.id)                       // editor: done -> not done (pending setDone(false))
        try widgetStore.mutate { $0.setDone(true, id: a.id, now: self.clock.current) }
        model.commitNow()
        XCTAssertEqual(store.load()[a.id]?.isDone, false)
        XCTAssertEqual(model.activeRows.map(\.id), [a.id])
    }

    func test04_toggleMergesWithPendingUpsert() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setText("A2", for: a.id)
        model.toggleDone(id: a.id)
        model.setText("A3", for: a.id)                   // later edit keeps the done override
        model.commitNow()
        let stored = store.load()[a.id]
        XCTAssertEqual(stored?.text, "A3")
        XCTAssertEqual(stored?.isDone, true)
    }

    func test05_staleEditorToggleOntoAlreadyToggledGoalIsConsistent() throws {
        let a = goal("A")
        try seed([a]); model.load()
        try widgetStore.mutate { $0.toggleDone(id: a.id, now: self.clock.current) }  // editor rows are stale (still active)
        model.toggleDone(id: a.id)                       // user marks it done in the editor
        model.commitNow()
        XCTAssertEqual(store.load()[a.id]?.isDone, true)
        XCTAssertEqual(model.completedRows.map(\.id), [a.id])
    }

    func test06_flushReloadsRowsFromReturnedListSoOtherWidgetChangesShow() throws {
        let a = goal("A"), b = goal("B", created: 1)
        try seed([a, b]); model.load()
        try widgetStore.mutate { _ = $0.remove(id: b.id, now: self.clock.current) }   // deleted from the widget side
        model.setText("A2", for: a.id)
        model.commitNow()
        XCTAssertEqual(model.rows.map(\.id), [a.id])
        XCTAssertEqual(store.load().goals.count, 1)
    }

    // MARK: - Never persisting empty + undated rows

    func test07_emptyDraftIsNeverPersisted() throws {
        model.load()
        let id = model.addRow()
        model.commitNow()
        XCTAssertTrue(store.load().goals.isEmpty)
        XCTAssertFalse(model.hasPendingEdits)
        XCTAssertEqual(model.rows.map(\.id), [id], "the draft survives commitNow as a local row")
    }

    func test08_whitespaceOnlyDraftIsNeverPersisted() async throws {
        model.load()
        let id = model.addRow()
        model.setText("   \n ", for: id)
        model.commitNow()
        try await settle()
        XCTAssertTrue(store.load().goals.isEmpty)
        XCTAssertNotNil(row(id))
    }

    func test09_datedEmptyRowIsPersisted() throws {
        model.load()
        let id = model.addRow()
        model.setDate(base, for: id)
        model.commitNow()
        XCTAssertEqual(store.load().goals.count, 1)
        XCTAssertEqual(store.load()[id]?.text, "")
    }

    // MARK: - Delete / remove

    func test10_deletePersistsImmediately() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setText("A2", for: a.id)                 // unflushed edit pending
        model.deleteRow(id: a.id)
        XCTAssertEqual(store.load().goals.isEmpty, true, "no debounce wait needed")
        XCTAssertFalse(model.hasPendingEdits)
        XCTAssertTrue(model.rows.isEmpty)
    }

    func test11_deleteDraftDiscardsPendingText() async throws {
        model.load()
        let id = model.addRow()
        model.setText("typed", for: id)
        model.deleteRow(id: id)
        try await settle()
        XCTAssertTrue(store.load().goals.isEmpty)
        XCTAssertFalse(model.hasPendingEdits)
    }

    func test12_removeIfEmptyRemovesPersistedGoal() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setText("", for: a.id)
        model.removeIfEmpty(id: a.id)
        model.commitNow()
        XCTAssertTrue(store.load().goals.isEmpty)
        XCTAssertTrue(model.rows.isEmpty)
    }

    func test13_removeIfEmptyIgnoresNonEmptyAndDatedRows() throws {
        let a = goal("A"), b = goal("B", created: 1)
        try seed([a, b]); model.load()
        model.setText("", for: a.id)
        model.setDate(base, for: a.id)                   // dated -> not "new"
        model.removeIfEmpty(id: a.id)
        model.removeIfEmpty(id: b.id)                    // has text
        model.commitNow()
        XCTAssertEqual(Set(store.load().goals.map(\.id)), [a.id, b.id])
        XCTAssertEqual(model.rows.count, 2)
    }

    func test14_deleteClearsEditingRowID() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setEditingRowID(a.id)
        model.deleteRow(id: a.id)
        XCTAssertNil(model.editingRowID, "a deleted row can no longer be edited; reload-on-activation must not stay blocked")
    }

    // MARK: - Debounce / flush ordering

    func test15_rapidEditsCoalesceIntoOneCommit() async throws {
        let a = goal("A")
        try seed([a]); model.load()
        for i in 1...8 { model.setText("edit \(i)", for: a.id); clock.advance(0.01) }
        XCTAssertEqual(probe.mutateCalls, 0, "nothing written before the debounce elapses")
        try await settle()
        XCTAssertEqual(probe.mutateCalls, 1, "one store mutation for the burst")
        XCTAssertEqual(store.load()[a.id]?.text, "edit 8")
        XCTAssertFalse(model.hasPendingEdits)
    }

    func test16_commitNowFlushesBeforeDebounceAndCancelsTimer() async throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setText("now", for: a.id)
        model.commitNow()
        XCTAssertEqual(store.load()[a.id]?.text, "now")
        try await settle()
        XCTAssertEqual(probe.mutateCalls, 1, "the cancelled timer does not write a second time")
    }

    func test17_failedCommitKeepsPendingAndRetries() throws {
        let a = goal("A")
        try seed([a]); model.load()
        probe.failWrites = true
        model.setText("A2", for: a.id)
        model.commitNow()
        XCTAssertTrue(model.hasPendingEdits)
        XCTAssertNotNil(model.lastError)
        XCTAssertEqual(store.load()[a.id]?.text, "A", "file untouched")
        probe.failWrites = false
        model.commitNow()
        XCTAssertFalse(model.hasPendingEdits)
        XCTAssertNil(model.lastError)
        XCTAssertEqual(store.load()[a.id]?.text, "A2")
    }

    // MARK: - Regression: clearing a persisted goal's text must not be undone by the debounce

    func test18_clearedTextStaysClearedAfterDebounceAndBlurDeletes() async throws {
        let a = goal("Старая цель"), b = goal("B", created: 1)
        try seed([a, b]); model.load()
        model.setText("", for: a.id)
        try await settle()                                   // debounce fires while the row is still focused
        XCTAssertEqual(row(a.id)?.text, "", "the flush must not re-import the stored text over the user's clearing")
        XCTAssertEqual(store.load()[a.id]?.text, "Старая цель", "empty+undated rows are never written")
        model.removeIfEmpty(id: a.id)                    // blur
        model.commitNow()
        XCTAssertEqual(store.load().goals.map(\.id), [b.id], "blur deletes the emptied goal")
    }

    // MARK: - reloadFromStore guards

    func test19_reloadBlockedWhileEditsPending() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setText("A2", for: a.id)
        try widgetStore.mutate { _ = $0.add(text: "From widget", now: self.clock.current) }
        model.reloadFromStore()
        XCTAssertEqual(model.rows.count, 1, "no reload while a change is pending")
        model.commitNow()                                // the commit itself refreshes from the returned list
        XCTAssertEqual(model.rows.count, 2)
        XCTAssertEqual(store.load()[a.id]?.text, "A2")
    }

    func test20_reloadBlockedWhileRowIsFocused() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setEditingRowID(a.id)
        try widgetStore.mutate { _ = $0.add(text: "From widget", now: self.clock.current) }
        model.reloadFromStore()
        XCTAssertEqual(model.rows.count, 1)
        model.setEditingRowID(nil)
        model.reloadFromStore()
        XCTAssertEqual(model.rows.count, 2)
    }

    func test21_reloadPreservesEmptyDrafts() throws {
        model.load()
        let top = model.addRow()
        let below = model.addRow(after: top)
        try widgetStore.mutate { _ = $0.add(text: "From widget", now: self.clock.current) }
        model.reloadFromStore()
        XCTAssertEqual(model.activeRows.map(\.id), [top, below, try XCTUnwrap(store.load().goals.first?.id)])
        XCTAssertEqual(model.activeRows.last?.text, "From widget")
    }

    // MARK: - Deep links

    func test22_handleAddURLCreatesFocusedDraft() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.handle(url: DeepLink.add)
        XCTAssertEqual(model.activeRows.first?.text, "", "new draft at the top of the active list")
        let id = try XCTUnwrap(model.consumeFocusRequest())
        XCTAssertEqual(model.activeRows.first?.id, id)
        XCTAssertNil(model.consumeFocusRequest(), "focus request is consumed once")
        XCTAssertTrue(store.load().goals.isEmpty == false, "nothing persisted by the deep link itself")
        XCTAssertEqual(store.load().goals.count, 1)
    }

    func test23_handleEditorURLOrForeignSchemeIsNoOp() throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.handle(url: DeepLink.editor)
        model.handle(url: URL(string: "https://example.com/add")!)
        XCTAssertEqual(model.rows.count, 1)
        XCTAssertNil(model.pendingFocusID)
    }

    // MARK: - Row placement

    func test24_addRowAnchors() throws {
        let a = goal("A"), b = goal("B", created: 1)
        try seed([a, b]); model.load()
        let storedOrder = model.activeRows.map(\.id)          // undated: newest created first -> [b, a]
        XCTAssertEqual(storedOrder, [b.id, a.id])
        let top = model.addRow()
        XCTAssertEqual(model.activeRows.map(\.id), [top] + storedOrder)
        let belowA = model.addRow(after: a.id)
        XCTAssertEqual(model.activeRows.map(\.id), [top, b.id, a.id, belowA])
    }

    func test25_returnFlowCommitsThenAnchorsBelow() throws {
        let a = goal("A")
        try seed([a]); model.load()
        clock.advance(60)
        let first = model.addRow()                       // user types into the draft, hits Return
        model.setText("typed", for: first)
        model.commitNow()
        let next = model.addRow(after: first)
        XCTAssertEqual(model.activeRows.map(\.id), [first, next, a.id], "undated drafts: newest created first")
        XCTAssertEqual(store.load()[first]?.text, "typed")
    }

    // MARK: - Corrupt store notice (follow-up from review-core)

    private var fileURL: URL { dir.appendingPathComponent("goals.json") }

    private func corruptFile() throws {
        try Data("{ this is not goals.json".utf8).write(to: fileURL)
    }

    func test26_corruptFileOnLoadShowsNoticeAndKeepsEditorUsable() throws {
        let a = goal("A")
        try seed([a])
        try corruptFile()
        model.load()
        XCTAssertEqual(model.rows.isEmpty, true)
        guard case .corrupt? = model.storeNotice else { return XCTFail("a corrupt goals file must be surfaced, not silently shown as an empty list") }
        let id = model.addRow()
        model.setText("new", for: id)
        model.commitNow()                                  // first write: core quarantines the damaged file first
        XCTAssertEqual(store.load().goals.map(\.text), ["new"])
        XCTAssertNil(store.lastLoadFailure)
        guard case .corrupt? = model.storeNotice else { return XCTFail("notice stays until dismissed") }
        let copies = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains(".corrupt-") }
        XCTAssertEqual(copies.count, 1, "core kept one copy of the damaged file: \(copies)")
        model.dismissStoreNotice()
        XCTAssertNil(model.storeNotice)
        model.reloadFromStore()                           // same failure object is not re-surfaced
        XCTAssertNil(model.storeNotice)
    }

    func test27_corruptFileDetectedOnActivationReload() throws {
        let a = goal("A")
        try seed([a]); model.load()
        XCTAssertNil(model.storeNotice)
        try corruptFile()
        try widgetStore.mutate { _ = $0.toggleDone(id: a.id, now: self.clock.current) }   // widget side: reads empty, quarantines, writes
        model.reloadFromStore()
        XCTAssertNil(store.lastLoadFailure, "the widget's write already replaced the damaged file")
        XCTAssertNil(model.storeNotice, "nothing to report once the file reads fine again")
        try corruptFile()                                 // damaged after that, nobody wrote yet
        model.reloadFromStore()
        guard case .corrupt? = model.storeNotice else { return XCTFail("corruption seen on reload must be surfaced") }
    }

    func test28_whitespaceOnlyEditOfPersistedRowIsTreatedAsEmpty() async throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setText("  \t\n ", for: a.id)
        try await settle()                                // debounce fires while still focused
        XCTAssertEqual(row(a.id)?.text, "  \t\n ", "local state kept (empty after trimming), stored text not re-imported")
        XCTAssertEqual(store.load()[a.id]?.text, "A", "whitespace-only row is never written")
        model.removeIfEmpty(id: a.id)
        model.commitNow()
        XCTAssertTrue(store.load().goals.isEmpty, "blur deletes the whitespace-only goal")
    }

    // MARK: - Widget reload coalescing (injected counter, no WidgetKit)

    /// Model wired to a reload counter with a short trailing window.
    private func countingModel(_ counter: ReloadCounter, trailingDelay: TimeInterval) -> EditorModel {
        let clock = self.clock!
        return EditorModel(store: probe, reloadWidgets: false, saveDelay: .milliseconds(40),
                           trailingReloadDelay: trailingDelay, reloadAction: { counter.increment() },
                           now: { clock.current })
    }

    func test29_saveReloadsImmediatelyThenOnceTrailing() async throws {
        let counter = ReloadCounter()
        let m = countingModel(counter, trailingDelay: 0.15)
        let a = goal("A")
        try seed([a]); m.load()
        m.setText("A2", for: a.id)
        try await settle()   // debounce commits (immediate reload), trailing fires after
        XCTAssertEqual(store.load()[a.id]?.text, "A2")
        XCTAssertEqual(counter.count, 2, "one immediate reload after the save + one trailing reload")
    }

    func test30_burstOfSavesCoalescesToSingleTrailingReload() async throws {
        let counter = ReloadCounter()
        let m = countingModel(counter, trailingDelay: 0.15)
        let a = goal("A")
        try seed([a]); m.load()
        for i in 1...3 {
            m.setText("edit \(i)", for: a.id)
            m.commitNow()
        }
        XCTAssertEqual(counter.count, 3, "each save reloads immediately")
        try await settle()
        XCTAssertEqual(counter.count, 4, "exactly one trailing reload after the burst, not one per edit")
        XCTAssertEqual(store.load()[a.id]?.text, "edit 3")
    }

    func test31_resignActiveReloadsOnceOnlyAfterRecentSave() throws {
        let counter = ReloadCounter()
        let m = countingModel(counter, trailingDelay: 2)
        let a = goal("A")
        try seed([a]); m.load()
        m.setText("A2", for: a.id)
        m.commitNow()
        XCTAssertEqual(counter.count, 1)
        m.handleResignActive()
        XCTAssertEqual(counter.count, 2, "resign within the trailing window reloads once now")
        m.handleResignActive()
        XCTAssertEqual(counter.count, 2, "the recent-save timestamp is consumed")
        m.setText("A3", for: a.id)
        m.commitNow()
        XCTAssertEqual(counter.count, 3)
        clock.advance(3)   // beyond the 2 s trailing window (fake clock)
        m.handleResignActive()
        XCTAssertEqual(counter.count, 3, "no resign reload when the last save is stale")
    }

    // MARK: - Regression: debounced autosave must not clobber the row being edited

    func test32_trailingSpaceSurvivesDebouncedFlushWhileEditing() async throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setEditingRowID(a.id)
        model.setText("A edited ", for: a.id)
        try await settle()                                // debounce flush while still focused
        XCTAssertEqual(row(a.id)?.text, "A edited ", "trailing space kept verbatim under the caret")
        XCTAssertEqual(store.load()[a.id]?.text, "A edited", "storage stays trimmed")
        let current = try XCTUnwrap(row(a.id)?.text)
        model.setText(current + "more", for: a.id)
        model.commitNow()
        XCTAssertEqual(store.load()[a.id]?.text, "A edited more", "next word did not stick to the previous one")
    }

    func test33_leadingAndTrailingSpacesSurviveFlushWhileEditing() async throws {
        let a = goal("A")
        try seed([a]); model.load()
        model.setEditingRowID(a.id)
        model.setText("  A2  ", for: a.id)
        try await settle()                                // debounce flush while still focused
        XCTAssertEqual(row(a.id)?.text, "  A2  ", "leading and trailing spaces kept while editing")
        XCTAssertEqual(store.load()[a.id]?.text, "A2", "storage stays trimmed")
        model.setEditingRowID(nil)
        model.commitNow()
        XCTAssertEqual(store.load()[a.id]?.text, "A2", "stored text is trimmed and nothing was lost")
    }
}
