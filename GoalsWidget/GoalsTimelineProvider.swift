import Foundation
import GoalsCore
import WidgetKit
import WidgetViews
import os

/// One timeline entry: the date the system should show it from, plus the
/// fully-computed snapshot for that date.
///
/// The snapshot is self-contained (goals, statuses and date labels were all
/// computed for `date` in the provider process), so the view renders only
/// from `entry` and never calls `Date()`.
struct GoalsTimelineEntry: TimelineEntry {
    /// Moment from which this entry is relevant.
    let date: Date
    /// Snapshot computed with `now` equal to `date`.
    let snapshot: GoalSnapshot
}

/// Timeline provider backing the Goals widget.
///
/// Entries are produced by the pure static `timelineEntries(now:calendar:locale:store:)`
/// below: one entry for `now`, then one entry per following midnight for
/// 7 days, each snapshot computed with that entry's date so relative labels
/// («сегодня»/«завтра»/просрочено) stay correct without a reload. The reload
/// policy is `.atEnd`; the app and the toggle intent reload explicitly via
/// `WidgetReloader`. Sample data is used only for the gallery
/// placeholder/preview when the store is empty — never in the real timeline.
struct GoalsTimelineProvider: TimelineProvider {
    /// Shared goal store (production default: the file store shared with the app).
    let store: any GoalStoring

    /// Creates a provider.
    /// - Parameter store: goal store to read snapshots from.
    init(store: any GoalStoring = GoalFileStore()) {
        self.store = store
    }

    /// Logger for timeline requests (subsystem matches the appex bundle id).
    private static let logger = Logger(subsystem: "com.andrway.goals.widget", category: "timeline")

    /// Row limit requested from `GoalQueries.snapshot`.
    ///
    /// Extra-large uses up to 8 dated + 4 undated upcoming rows, so the
    /// default limit of 8 would truncate it; 12 covers the widest family.
    static let snapshotLimit: Int = 12

    /// Gallery placeholder: the real snapshot for now, or sample data when the store is empty.
    func placeholder(in context: Context) -> GoalsTimelineEntry {
        let started = Date()
        let now = Date()
        let snapshot = Self.previewSnapshot(now: now, calendar: Calendar.current, locale: Locale.current, store: store)
        Self.log(context: context, entryCount: 1, snapshot: snapshot, store: store, elapsedSince: started)
        return GoalsTimelineEntry(date: now, snapshot: snapshot)
    }

    /// Fast snapshot for the gallery/system preview.
    ///
    /// In preview (`context.isPreview`) the placeholder rule applies: real
    /// data when the store is non-empty, sample data when it is empty.
    /// Outside preview the real snapshot for now is returned.
    func getSnapshot(in context: Context, completion: @escaping (GoalsTimelineEntry) -> Void) {
        let started = Date()
        let now = Date()
        let snapshot: GoalSnapshot
        if context.isPreview {
            snapshot = Self.previewSnapshot(now: now, calendar: Calendar.current, locale: Locale.current, store: store)
        } else {
            let list = store.load()
            snapshot = GoalQueries.snapshot(of: list.goals, limit: Self.snapshotLimit, now: now, calendar: Calendar.current, locale: Locale.current)
        }
        Self.log(context: context, entryCount: 1, snapshot: snapshot, store: store, elapsedSince: started)
        completion(GoalsTimelineEntry(date: now, snapshot: snapshot))
    }

    /// Real timeline: `now` plus one entry per next midnight for 7 days (8 entries), policy `.atEnd`.
    ///
    /// An empty store yields real empty snapshots here — sample data is
    /// never served in the timeline, only in placeholder/preview.
    func getTimeline(in context: Context, completion: @escaping (Timeline<GoalsTimelineEntry>) -> Void) {
        let started = Date()
        let now = Date()
        let entries = Self.timelineEntries(now: now, calendar: Calendar.current, locale: Locale.current, store: store)
        let firstSnapshot = entries.first?.snapshot
            ?? GoalQueries.snapshot(of: [], limit: Self.snapshotLimit, now: now, calendar: Calendar.current, locale: Locale.current)
        Self.log(context: context, entryCount: entries.count, snapshot: firstSnapshot, store: store, elapsedSince: started)
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    /// Builds the real timeline entries from the store's current goals.
    ///
    /// Pure with respect to its inputs: loads the goal list once, then
    /// computes one snapshot per entry date. Entry 0 is dated `now`; entries
    /// 1...7 are dated successive start-of-day midnights after `now`
    /// (calendar arithmetic, so DST days still advance by one calendar day).
    /// Each entry's snapshot is computed with `now` equal to its entry date.
    ///
    /// - Parameters:
    ///   - now: reference moment for the first entry.
    ///   - calendar: calendar used for day boundaries and statuses.
    ///   - locale: locale used for date labels.
    ///   - store: store to load goals from (called once).
    /// - Returns: `now` entry plus up to 7 midnight entries (8 total in practice).
    static func timelineEntries(now: Date, calendar: Calendar, locale: Locale, store: any GoalStoring) -> [GoalsTimelineEntry] {
        let goals = store.load().goals
        return entries(now: now, calendar: calendar, locale: locale, goals: goals)
    }

    /// Snapshot for placeholder/preview: real data, or sample data when the store is empty.
    static func previewSnapshot(now: Date, calendar: Calendar, locale: Locale, store: any GoalStoring) -> GoalSnapshot {
        let list = store.load()
        let snapshot = GoalQueries.snapshot(of: list.goals, limit: Self.snapshotLimit, now: now, calendar: calendar, locale: locale)
        if snapshot.isEmpty {
            return SampleGoals.snapshot(now: now, calendar: calendar, locale: locale)
        }
        return snapshot
    }

    /// Entry dates and snapshots for an already-loaded goal list (shared by `timelineEntries`).
    private static func entries(now: Date, calendar: Calendar, locale: Locale, goals: [Goal]) -> [GoalsTimelineEntry] {
        var result: [GoalsTimelineEntry] = [
            GoalsTimelineEntry(
                date: now,
                snapshot: GoalQueries.snapshot(of: goals, limit: Self.snapshotLimit, now: now, calendar: calendar, locale: locale)
            )
        ]
        var dayStart = calendar.startOfDay(for: now)
        for _ in 0..<7 {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { break }
            dayStart = calendar.startOfDay(for: nextDay)
            result.append(
                GoalsTimelineEntry(
                    date: dayStart,
                    snapshot: GoalQueries.snapshot(of: goals, limit: Self.snapshotLimit, now: dayStart, calendar: calendar, locale: locale)
                )
            )
        }
        return result
    }

    /// Stable printable name for a widget family (avoids depending on descriptions).
    ///
    /// Equality chain rather than a switch: the SDK-known
    /// `.systemExtraLargePortrait` case is macOS 27-only and must not be
    /// referenced from a macOS 14 target; it (and any future case) falls
    /// through to the raw-value label.
    private static func familyName(_ family: WidgetFamily) -> String {
        if family == .systemSmall { return "systemSmall" }
        if family == .systemMedium { return "systemMedium" }
        if family == .systemLarge { return "systemLarge" }
        if family == .systemExtraLarge { return "systemExtraLarge" }
        return "unknown(\(family.rawValue))"
    }

    /// Whether the store recorded a load failure, when it can report one (`GoalFileStore`).
    private static func loadFailureDescription(store: any GoalStoring) -> String {
        guard let fileStore = store as? GoalFileStore else { return "unknown-store" }
        switch fileStore.lastLoadFailure {
        case .none:
            return "none"
        case .some(.missing):
            return "missing"
        case let .some(.corrupt(message)):
            return "corrupt(\(message))"
        }
    }

    /// Logs one timeline request: family, entry count, first-entry active/overdue counts, load failure, elapsed time.
    private static func log(context: Context, entryCount: Int, snapshot: GoalSnapshot, store: any GoalStoring, elapsedSince started: Date) {
        let elapsedMs = Date().timeIntervalSince(started) * 1000
        let family = familyName(context.family)
        let failure = loadFailureDescription(store: store)
        logger.info("timeline request family=\(family, privacy: .public) entries=\(entryCount, privacy: .public) active=\(snapshot.activeCount, privacy: .public) overdue=\(snapshot.overdueCount, privacy: .public) storeFailure=\(failure, privacy: .public) elapsedMs=\(elapsedMs, privacy: .public)")
    }
}