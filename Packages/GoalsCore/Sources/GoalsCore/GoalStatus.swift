import Foundation

/// Due-date status of a goal relative to a reference day.
///
/// Payload invariants: overdue(days:) carries days >= 1;
/// upcoming(days:) carries days >= 2 (1 day is tomorrow).
public enum GoalStatus: Equatable, Hashable, Sendable {
    /// No due date.
    case undated
    /// Due in the past, days whole calendar days ago (>= 1).
    case overdue(days: Int)
    /// Due today.
    case today
    /// Due tomorrow.
    case tomorrow
    /// Due in days whole calendar days (>= 2), beyond tomorrow.
    case upcoming(days: Int)
}

/// Presentation-ready row for widgets.
public struct GoalViewItem: Identifiable, Equatable, Hashable, Sendable {
    /// Identity of the source goal.
    public let id: UUID
    /// Goal text (already trimmed by GoalList mutators).
    public let text: String
    /// Whether the goal is completed.
    public let isDone: Bool
    /// Due-date status relative to the snapshot's reference day.
    public let status: GoalStatus
    /// Locale-aware due label, or nil when the goal is undated.
    public let dateLabel: String?

    /// Creates a presentation row.
    public init(id: UUID, text: String, isDone: Bool, status: GoalStatus, dateLabel: String?) {
        self.id = id
        self.text = text
        self.isDone = isDone
        self.status = status
        self.dateLabel = dateLabel
    }
}

/// Immutable slice of the list that widgets render.
public struct GoalSnapshot: Equatable, Sendable {
    /// Moment the snapshot was generated (the now passed to GoalQueries.snapshot).
    public let generatedAt: Date
    /// Active goals in display order, at most the requested limit.
    public let upcoming: [GoalViewItem]
    /// Most recently completed goals, at most the requested limit.
    public let completed: [GoalViewItem]
    /// All active goals (ignores the limit).
    public let activeCount: Int
    /// All completed goals (ignores the limit).
    public let completedCount: Int
    /// Active goals with status overdue (ignores the limit).
    public let overdueCount: Int

    /// Creates a snapshot from already-computed slices and counts.
    public init(
        generatedAt: Date,
        upcoming: [GoalViewItem],
        completed: [GoalViewItem],
        activeCount: Int,
        completedCount: Int,
        overdueCount: Int
    ) {
        self.generatedAt = generatedAt
        self.upcoming = upcoming
        self.completed = completed
        self.activeCount = activeCount
        self.completedCount = completedCount
        self.overdueCount = overdueCount
    }

    /// True when there are no goals at all (both counts are zero, regardless of the limit).
    public var isEmpty: Bool {
        activeCount == 0 && completedCount == 0
    }
}