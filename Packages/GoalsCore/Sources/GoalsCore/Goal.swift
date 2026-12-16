import Foundation

/// One line of the user's plan: short text + optional due date.
///
/// Invariants maintained by GoalList mutators (direct construction is
/// trusted): text is trimmed of surrounding whitespace/newlines and a
/// non-nil dueDate is start-of-day in the calendar used at mutation time.
public struct Goal: Codable, Identifiable, Equatable, Hashable, Sendable {
    /// Stable identity of the goal.
    public var id: UUID
    /// Trimmed goal text.
    public var text: String
    /// Due date, or nil for an undated goal. When set via GoalList, start of a calendar day.
    public var dueDate: Date?
    /// Whether the goal is completed.
    public var isDone: Bool
    /// Creation timestamp.
    public var createdAt: Date
    /// Last-modification timestamp.
    public var updatedAt: Date

    /// Creates a goal. Defaults give a fresh, active, undated goal.
    public init(
        id: UUID = UUID(),
        text: String,
        dueDate: Date? = nil,
        isDone: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.dueDate = dueDate
        self.isDone = isDone
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}