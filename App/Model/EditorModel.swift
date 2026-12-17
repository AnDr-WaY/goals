import Foundation
import Observation
import GoalsCore
import os

extension Goal {
    /// Convenience conversion from a draft row (createdAt/updatedAt carried over; GoalList.upsert re-stamps).
    init(row: EditorModel.Row) {
        self.init(id: row.id, text: row.text, dueDate: row.dueDate, isDone: row.isDone, createdAt: row.createdAt, updatedAt: row.updatedAt)
    }
}

/// Main-actor editor state: draft rows + merge-safe, debounced persistence.
///
/// Persistence model: edits queue per-row changes (upsert / setDone / remove).
/// A flush applies the queue inside ONE store mutation against the freshest
/// stored list (GoalStoring.mutate; GoalFileStore overrides it under its locks),
/// so goals changed by another process (widget toggles) are never overwritten:
/// text/date upserts preserve the stored isDone unless the editor itself
/// toggled the row since the last flush. Empty rows (no text, no date) are
/// never persisted. Deletions flush immediately; everything else debounces.
@MainActor
@Observable
public final class EditorModel {

    /// One editable line: either a persisted goal or a local draft.
    public struct Row: Identifiable, Equatable, Sendable {
        /// Stable identity (matches Goal.id once persisted).
        public var id: UUID
        /// Current draft text (untrimmed; trimming happens in GoalsCore on save).
        public var text: String
        /// Current draft due date, nil = undated.
        public var dueDate: Date?
        /// Whether the goal is completed.
        public var isDone: Bool
        /// Creation timestamp (draft creation time for new rows).
        public var createdAt: Date
        /// Last local modification timestamp.
        public var updatedAt: Date

        /// Creates a draft row.
        public init(id: UUID, text: String, dueDate: Date?, isDone: Bool, createdAt: Date, updatedAt: Date) {
            self.id = id
            self.text = text
            self.dueDate = dueDate
            self.isDone = isDone
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }

        /// True for a row that would never be persisted: no text and no date.
        public var isNew: Bool {
            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && dueDate == nil
        }
    }

    /// Queued per-row change, applied against the freshest stored list at flush time.
    private enum PendingChange {
        /// Text/date edit. doneOverride nil means keep whatever is stored (merge-safe).
        case upsert(Row, doneOverride: Bool?)
        /// Done-flag-only change (never touches text/date).
        case setDone(Bool)
        /// Removal.
        case remove
    }

    /// Where a draft row sits relative to persisted rows.
    private enum DraftAnchor {
        case top
        case after(UUID)
    }

    private let store: any GoalStoring
    private let reloadWidgetsEnabled: Bool
    /// Test injection: when set, widget reloads go through this closure
    /// instead of WidgetReloader (no real WidgetCenter calls from tests).
    private let reloadAction: (() -> Void)?
    /// Trailing-reload window in seconds (default 2): a burst of saves whose
    /// immediate reloads chronod throttled still ends with one final reload
    /// this long after the last edit/save.
    private let trailingReloadDelay: TimeInterval
    private let saveDelay: Duration
    private let now: @Sendable () -> Date
    private let logger = Logger(subsystem: "com.andrway.goals", category: "editor")

    /// All rows: persisted goals (active block in GoalQueries.active order, then
    /// completed in GoalQueries.completed order) plus local empty drafts.
    public private(set) var rows: [Row] = []
    /// Whether the completed section is expanded (collapsed by default).
    public var showCompleted: Bool = false
    /// Last persistence failure description (logging only, never shown modally).
    public private(set) var lastError: String?
    /// Row currently being edited (text field focused); blocks reload-on-activation.
    public private(set) var editingRowID: UUID?
    /// Row id the view should focus next (set by addRow / goals://add).
    public private(set) var pendingFocusID: UUID?
    /// Store failure the user should know about (only .corrupt is surfaced): a damaged
    /// goals file reads as an empty list (GoalStoring.load never throws), which would
    /// otherwise silently look like "all goals gone". Stays until dismissStoreNotice();
    /// editing is never blocked (GoalsCore keeps a copy of the damaged file before the
    /// next write, see GoalFileStore). nil when there is nothing to show.
    public private(set) var storeNotice: GoalLoadFailure?

    private var dismissedFailure: GoalLoadFailure?
    private var pending: [UUID: PendingChange] = [:]
    private var pendingOrder: [UUID] = []
    private var persistedIDs: Set<UUID> = []
    private var draftAnchors: [UUID: DraftAnchor] = [:]
    private var draftOrder: [UUID] = []
    private var saveTask: Task<Void, Never>?
    private var trailingReloadTask: Task<Void, Never>?
    /// When the last successful commit landed (injected clock), for the
    /// resign-active trailing reload.
    private var lastSuccessfulSaveAt: Date?
    private var didLoad = false

    /// True while edits wait for the debounced flush.
    public var hasPendingEdits: Bool { !pending.isEmpty }

    /// Creates the model. reloadWidgets false is for tests (no WidgetKit calls);
    /// reloadAction, when set, replaces the WidgetReloader call entirely
    /// (counter injection for tests) and implies no WidgetKit calls.
    public init(
        store: any GoalStoring = GoalFileStore(),
        reloadWidgets: Bool = true,
        saveDelay: Duration = .milliseconds(300),
        trailingReloadDelay: TimeInterval = 2,
        reloadAction: (() -> Void)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.reloadWidgetsEnabled = reloadWidgets
        self.saveDelay = saveDelay
        self.trailingReloadDelay = trailingReloadDelay
        self.reloadAction = reloadAction
        self.now = now
    }

    // MARK: - Derived rows

    /// Active rows in GoalQueries.active order; draft rows keep their insertion anchor.
    public var activeRows: [Row] {
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let persistedGoals = rows.filter { persistedIDs.contains($0.id) }.map { Goal(row: $0) }
        var result = GoalQueries.active(persistedGoals, now: now()).compactMap { byID[$0.id] }
        for draft in draftRows where !draft.isDone {
            insert(draft, into: &result)
        }
        return result
    }

    /// Completed rows in GoalQueries.completed order.
    public var completedRows: [Row] {
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let persistedGoals = rows.filter { persistedIDs.contains($0.id) }.map { Goal(row: $0) }
        var result = GoalQueries.completed(persistedGoals).compactMap { byID[$0.id] }
        for draft in draftRows where draft.isDone {
            result.insert(draft, at: 0)
        }
        return result
    }

    /// Local-only rows (never persisted yet), in creation order.
    private var draftRows: [Row] {
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ordered = draftOrder.compactMap { byID[$0] }.filter { !persistedIDs.contains($0.id) }
        let known = Set(ordered.map(\.id))
        ordered += rows.filter { !persistedIDs.contains($0.id) && !known.contains($0.id) }
        return ordered
    }

    /// Inserts a draft row at its anchor (top of active, or right below the anchor row).
    private func insert(_ draft: Row, into array: inout [Row]) {
        switch draftAnchors[draft.id] {
        case .after(let anchorID):
            if let index = array.firstIndex(where: { $0.id == anchorID }) {
                array.insert(draft, at: index + 1)
            } else {
                array.append(draft)
            }
        case .top, nil:
            array.insert(draft, at: 0)
        }
    }

    // MARK: - Loading / reloading

    /// Loads rows from the store (launch path).
    public func load() {
        saveTask?.cancel()
        saveTask = nil
        trailingReloadTask?.cancel()
        trailingReloadTask = nil
        lastSuccessfulSaveAt = nil
        pending = [:]
        pendingOrder = []
        draftAnchors = [:]
        draftOrder = []
        let list = store.load()
        refreshStoreNotice()
        persistedIDs = Set(list.goals.map(\.id))
        rows = Self.rowsFromList(list, now: now())
        didLoad = true
        logger.info("Editor loaded \(list.goals.count, privacy: .public) goals")
    }

    /// Loads only on first call (safe to call from both app init and view appear).
    public func loadIfNeeded() {
        guard !didLoad else { return }
        load()
    }

    /// Re-reads the store (app activation / widget toggles) when nothing is
    /// pending and no row is being edited, so in-progress typing is never clobbered.
    public func reloadFromStore() {
        guard pending.isEmpty, editingRowID == nil else { return }
        let list = store.load()
        refreshStoreNotice()
        refreshRows(from: list)
    }

    /// Hides the store notice; the same failure is not surfaced again until a different one occurs.
    public func dismissStoreNotice() {
        dismissedFailure = storeNotice
        storeNotice = nil
    }

    /// Surfaces an undecodable goals file as a non-modal notice (see storeNotice).
    /// Called after every store read, including the read inside a commit.
    private func refreshStoreNotice() {
        guard let failure = store.lastLoadFailure, case .corrupt = failure, failure != dismissedFailure else { return }
        if storeNotice != failure {
            logger.error("Editor: goals file undecodable, showing an empty list (core keeps a copy before the next write): \(String(describing: failure), privacy: .private)")
        }
        storeNotice = failure
    }

    /// The view reports field focus here so reloadFromStore() can stay out of the way.
    public func setEditingRowID(_ id: UUID?) {
        editingRowID = id
    }

    /// Takes (and clears) the pending focus request for the view.
    public func consumeFocusRequest() -> UUID? {
        let id = pendingFocusID
        pendingFocusID = nil
        return id
    }

    // MARK: - Editing

    /// Adds an empty draft row: at the top of the active list (nil) or right below id.
    /// Returns the new row id (also stored in pendingFocusID for the view to focus).
    @discardableResult
    public func addRow(after id: UUID? = nil) -> UUID {
        let stamp = now()
        let row = Row(id: UUID(), text: "", dueDate: nil, isDone: false, createdAt: stamp, updatedAt: stamp)
        draftAnchors[row.id] = id.map(DraftAnchor.after) ?? .top
        draftOrder.append(row.id)
        if let id, let index = rows.firstIndex(where: { $0.id == id }) {
            rows.insert(row, at: index + 1)
        } else {
            rows.insert(row, at: 0)
        }
        pendingFocusID = row.id
        return row.id
    }

    /// Updates draft text and queues an upsert (debounced merge flush).
    public func setText(_ text: String, for id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].text = text
        rows[index].updatedAt = now()
        enqueueUpsert(rows[index])
        scheduleSave()
    }

    /// Updates draft due date and queues an upsert (debounced merge flush).
    public func setDate(_ date: Date?, for id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].dueDate = date
        rows[index].updatedAt = now()
        enqueueUpsert(rows[index])
        scheduleSave()
    }

    /// Flips the done flag locally and queues the change (debounced).
    public func toggleDone(id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].isDone.toggle()
        rows[index].updatedAt = now()
        switch pending[id] {
        case .upsert:
            pending[id] = .upsert(rows[index], doneOverride: rows[index].isDone)
        case .remove:
            break
        default:
            enqueue(id, .setDone(rows[index].isDone))
        }
        scheduleSave()
    }

    /// Deletes a row and persists the deletion immediately.
    public func deleteRow(id: UUID) {
        rows.removeAll { $0.id == id }
        draftAnchors[id] = nil
        draftOrder.removeAll { $0 == id }
        forgetEditingState(for: id)
        let wasPersisted = persistedIDs.contains(id)
        persistedIDs.remove(id)
        if wasPersisted {
            enqueue(id, .remove)
            commitNow()
        } else {
            pending[id] = nil
            pendingOrder.removeAll { $0 == id }
            if pending.isEmpty { saveTask?.cancel(); saveTask = nil }
        }
    }

    /// Blur cleanup: drops rows with empty text AND no date. Persisted rows
    /// emptied this way queue a removal (debounced; callers may commitNow()).
    public func removeIfEmpty(id: UUID) {
        guard let row = rows.first(where: { $0.id == id }), row.isNew else { return }
        rows.removeAll { $0.id == id }
        draftAnchors[id] = nil
        draftOrder.removeAll { $0 == id }
        forgetEditingState(for: id)
        if persistedIDs.contains(id) {
            persistedIDs.remove(id)
            enqueue(id, .remove)
            scheduleSave()
        } else {
            pending[id] = nil
            pendingOrder.removeAll { $0 == id }
            if pending.isEmpty { saveTask?.cancel(); saveTask = nil }
        }
    }

    /// Drops per-row focus bookkeeping for a row that is no longer displayed: a removed
    /// row can neither be edited nor focused, and a stale id would block
    /// reloadFromStore() (editingRowID) or aim the view's next focus at nothing.
    private func forgetEditingState(for id: UUID) {
        if editingRowID == id { editingRowID = nil }
        if pendingFocusID == id { pendingFocusID = nil }
    }

    // MARK: - Deep links

    /// goals://add creates a focused draft (via pendingFocusID); goals://editor is a no-op here
    /// (the app layer activates the app and opens the window).
    public func handle(url: URL) {
        guard url.scheme == DeepLink.scheme else { return }
        if url.host == DeepLink.add.host {
            _ = addRow()
        }
    }

    // MARK: - Persistence (debounced, merge-safe)

    /// Flushes queued changes now: one store mutation against the freshest list,
    /// then rows refresh from the returned list and widgets reload.
    public func commitNow() {
        saveTask?.cancel()
        saveTask = nil
        guard !pending.isEmpty else { return }
        let order = pendingOrder.filter { pending[$0] != nil }
        let changes = pending
        do {
            let returned = try performCommit(order: order, changes: changes)
            refreshStoreNotice()
            for id in order { pending[id] = nil }
            pendingOrder.removeAll { pending[$0] == nil }
            lastError = nil
            refreshRows(from: returned)
            lastSuccessfulSaveAt = now()
            reloadWidgetsNow()
            scheduleTrailingReload()
        } catch {
            lastError = String(describing: error)
            logger.error("Editor commit failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Applies queued ops to a fresh list via GoalStoring.mutate (GoalFileStore's
    /// locked override holds the cross-process lock; other implementations use
    /// the protocol's default load-apply-save).
    private func performCommit(order: [UUID], changes: [UUID: PendingChange]) throws -> GoalList {
        func apply(_ list: inout GoalList) {
            let stamp = now()
            for id in order {
                switch changes[id] {
                case .remove:
                    _ = list.remove(id: id, now: stamp)
                case .setDone(let done):
                    list.setDone(done, id: id, now: stamp)
                case .upsert(let row, let doneOverride):
                    let trimmed = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty || row.dueDate != nil else { continue }
                    var goal = Goal(row: row)
                    if let stored = list[id] {
                        goal.isDone = doneOverride ?? stored.isDone
                        goal.createdAt = stored.createdAt
                    }
                    list.upsert(goal, calendar: .current, now: stamp)
                case nil:
                    continue
                }
            }
        }
        return try store.mutate { (list: inout GoalList) -> GoalList in
            apply(&list)
            return list
        }
    }

    /// Rebuilds rows from a stored list, preserving local empty drafts at their anchors.
    ///
    /// A persisted goal whose local row the user emptied (no text, no date) also keeps
    /// its local empty state, at the stored goal's position: the flush never writes
    /// such a row (see performCommit), so importing the stored text here would silently
    /// undo the clearing before the blur that deletes the row (spec 4.5).
    ///
    /// Typing invariant: autosave must never rewrite the text under the caret.
    /// Storage trims on upsert (GoalList.upsert), so after a debounced flush the
    /// stored text can differ from the local row only by surrounding whitespace
    /// (a trailing space mid-word, leading spaces). Rebuilding verbatim would
    /// delete that space and glue the next word to the previous one. So when the
    /// row is being edited, or the local text differs from the stored text only
    /// by surrounding whitespace/newlines, the local text is kept verbatim and
    /// only the stored row's other fields (isDone, dueDate, timestamps) are taken.
    private func refreshRows(from list: GoalList) {
        let returnedIDs = Set(list.goals.map(\.id))
        let previous = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let preservedDrafts = rows.filter {
            !returnedIDs.contains($0.id)
                && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.dueDate == nil
        }
        let preservedIDs = Set(preservedDrafts.map(\.id))
        draftOrder = draftOrder.filter { preservedIDs.contains($0) }
        for draft in preservedDrafts where !draftOrder.contains(draft.id) {
            draftOrder.append(draft.id)
        }
        rows = Self.rowsFromList(list, now: now()).map { stored in
            guard let previousRow = previous[stored.id] else { return stored }
            if previousRow.isNew {
                return previousRow
            }
            let localTrimmed = previousRow.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if editingRowID == stored.id || localTrimmed == stored.text {
                var merged = stored
                merged.text = previousRow.text
                return merged
            }
            return stored
        }
        for draftID in draftOrder {
            if let draft = preservedDrafts.first(where: { $0.id == draftID }) {
                insert(draft, into: &rows)
            }
        }
        persistedIDs = returnedIDs
    }

    /// Stored goals in display block order: active (query order) then completed (query order).
    private static func rowsFromList(_ list: GoalList, now: Date) -> [Row] {
        let ordered = GoalQueries.active(list.goals, now: now, calendar: .current)
            + GoalQueries.completed(list.goals)
        return ordered.map {
            Row(id: $0.id, text: $0.text, dueDate: $0.dueDate, isDone: $0.isDone, createdAt: $0.createdAt, updatedAt: $0.updatedAt)
        }
    }

    /// Queues/merges an upsert for a row edit, preserving any earlier done override.
    private func enqueueUpsert(_ row: Row) {
        switch pending[row.id] {
        case .setDone(let done):
            pending[row.id] = .upsert(row, doneOverride: done)
        case .upsert(_, let doneOverride):
            pending[row.id] = .upsert(row, doneOverride: doneOverride)
        case .remove:
            break
        default:
            enqueue(row.id, .upsert(row, doneOverride: nil))
        }
    }

    /// Records a pending change, remembering first-touch order for deterministic flush.
    private func enqueue(_ id: UUID, _ change: PendingChange) {
        if pending[id] == nil { pendingOrder.append(id) }
        pending[id] = change
    }

    /// Reloads widgets now: the injected action when present (tests), else
    /// WidgetReloader when reloadWidgets is enabled. Immediate reloads stay
    /// the norm after every save; the trailing reload below is the backstop
    /// for bursts chronod throttled (externalRequestTimelineReloadFilter).
    private func reloadWidgetsNow() {
        if let reloadAction {
            reloadAction()
        } else if reloadWidgetsEnabled {
            WidgetReloader.reloadAll()
        }
    }

    /// (Re)schedules the single trailing reload trailingReloadDelay after
    /// the last edit/save: cancels the previous trailing task, so a burst
    /// of quick toggles produces exactly one late reload with the final
    /// state (called from scheduleSave and after every successful commit).
    private func scheduleTrailingReload() {
        trailingReloadTask?.cancel()
        let delay = trailingReloadDelay
        trailingReloadTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(max(0, Int(delay * 1000))))
            guard !Task.isCancelled else { return }
            trailingReloadTask = nil
            reloadWidgetsNow()
        }
    }

    /// App resigns active (wired in GoalsApp): when the last successful save
    /// landed within the trailing window, reload once now instead of waiting
    /// for the trailing task (which is cancelled; the save timestamp is
    /// consumed so a repeat call does not reload again).
    public func handleResignActive() {
        guard let lastSuccessfulSaveAt else { return }
        let age = now().timeIntervalSince(lastSuccessfulSaveAt)
        guard age >= 0, age <= trailingReloadDelay else { return }
        trailingReloadTask?.cancel()
        trailingReloadTask = nil
        self.lastSuccessfulSaveAt = nil
        reloadWidgetsNow()
    }

    /// (Re)schedules the debounced flush; rapid edits coalesce into one commit.
    /// Also (re)schedules the trailing reload after this last edit.
    private func scheduleSave() {
        saveTask?.cancel()
        let delay = saveDelay
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            commitNow()
        }
        scheduleTrailingReload()
    }
}