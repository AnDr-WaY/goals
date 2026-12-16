import Foundation

/// Pure widget timeline construction: entry dates plus a snapshot per date.
///
/// Kept in GoalsCore so the provider in the appex and the tests share one
/// implementation. Each snapshot is computed with now equal to its entry
/// date, so relative labels stay correct without a reload.
public enum GoalTimeline {

    /// One timeline entry: the moment it applies from, and its snapshot.
    public struct Entry: Equatable, Sendable {
        /// Moment from which this entry is relevant.
        public let date: Date
        /// Snapshot computed with now equal to date.
        public let snapshot: GoalSnapshot

        /// Creates an entry.
        public init(date: Date, snapshot: GoalSnapshot) {
            self.date = date
            self.snapshot = snapshot
        }
    }

    /// Entries at now plus one per next midnight (days of them).
    ///
    /// Entry 0 is dated now; entries 1...days are successive
    /// start-of-day midnights after now (calendar arithmetic, so a
    /// 23-hour spring-forward day still advances by one calendar day).
    /// The default (days: 7) therefore yields 8 entries.
    public static func entries(
        goals: [Goal],
        now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current,
        limit: Int = 12,
        days: Int = 7
    ) -> [Entry] {
        var result: [Entry] = [
            Entry(date: now, snapshot: GoalQueries.snapshot(of: goals, limit: limit, now: now, calendar: calendar, locale: locale))
        ]
        var dayStart = calendar.startOfDay(for: now)
        for _ in 0..<max(0, days) {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { break }
            dayStart = calendar.startOfDay(for: nextDay)
            result.append(
                Entry(
                    date: dayStart,
                    snapshot: GoalQueries.snapshot(of: goals, limit: limit, now: dayStart, calendar: calendar, locale: locale)
                )
            )
        }
        return result
    }
}