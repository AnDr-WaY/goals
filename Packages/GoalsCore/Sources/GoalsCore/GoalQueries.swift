import Foundation

/// Pure queries over goal arrays: ordering, status, view items, and snapshots.
///
/// All functions are deterministic for a given input order: Swift's sort is
/// stable, so ties not covered by the documented keys keep input order.
public enum GoalQueries {

    /// Active (not done): dated first ascending by dueDate (overdue first; ties by createdAt asc), then undated (newest created first).
    public static func active(
        _ goals: [Goal],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Goal] {
        // now/calendar are part of the frozen signature for symmetry with
        // status/snapshot; ordering itself depends only on stored dates:
        // overdue goals naturally sort first because their dueDate is smallest.
        _ = now
        _ = calendar
        let act = goals.filter { !$0.isDone }
        let dated = act
            .filter { $0.dueDate != nil }
            .sorted { lhs, rhs in
                let l = lhs.dueDate ?? .distantPast
                let r = rhs.dueDate ?? .distantPast
                if l != r { return l < r }
                return lhs.createdAt < rhs.createdAt
            }
        let undated = act
            .filter { $0.dueDate == nil }
            .sorted { $0.createdAt > $1.createdAt }
        return dated + undated
    }

    /// Done goals, most recently updated first.
    public static func completed(_ goals: [Goal]) -> [Goal] {
        goals
            .filter { $0.isDone }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Due status of a goal for the day containing now in calendar.
    public static func status(
        of goal: Goal,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> GoalStatus {
        guard let dueDate = goal.dueDate else { return .undated }
        let d = DateText.dayDistance(from: now, to: dueDate, calendar: calendar)
        if d < 0 { return .overdue(days: -d) }
        if d == 0 { return .today }
        if d == 1 { return .tomorrow }
        return .upcoming(days: d)
    }

    /// Builds the presentation row for one goal (status + locale-aware date label included).
    public static func viewItem(
        for goal: Goal,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> GoalViewItem {
        GoalViewItem(
            id: goal.id,
            text: goal.text,
            isDone: goal.isDone,
            status: status(of: goal, now: now, calendar: calendar),
            dateLabel: DateText.dueLabel(for: goal.dueDate, now: now, calendar: calendar, locale: locale)
        )
    }

    /// Builds a widget snapshot: upcoming = active prefix(limit); completed = completed prefix(limit); counts ignore the limit.
    public static func snapshot(
        of goals: [Goal],
        limit: Int = 8,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> GoalSnapshot {
        let clampedLimit = max(0, limit)
        let activeGoals = active(goals, now: now, calendar: calendar)
        let completedGoals = completed(goals)
        let overdueCount = activeGoals.reduce(0) { count, goal in
            if case .overdue = status(of: goal, now: now, calendar: calendar) {
                return count + 1
            }
            return count
        }
        return GoalSnapshot(
            generatedAt: now,
            upcoming: activeGoals.prefix(clampedLimit).map {
                viewItem(for: $0, now: now, calendar: calendar, locale: locale)
            },
            completed: completedGoals.prefix(clampedLimit).map {
                viewItem(for: $0, now: now, calendar: calendar, locale: locale)
            },
            activeCount: activeGoals.count,
            completedCount: completedGoals.count,
            overdueCount: overdueCount
        )
    }
}