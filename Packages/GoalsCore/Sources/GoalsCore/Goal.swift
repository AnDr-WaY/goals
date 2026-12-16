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

    private enum CodingKeys: String, CodingKey {
        case id, text, dueDate, isDone, createdAt, updatedAt
    }

    /// Lenient decoding: missing isDone defaults to false; missing
    /// createdAt/updatedAt fall back to each other, then to the Unix epoch,
    /// so one damaged goal field never fails the whole list. Unknown keys
    /// are ignored. id and text stay required.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        dueDate = try c.decodeIfPresent(Date.self, forKey: .dueDate)
        isDone = try c.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        let created = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        let updated = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        let epoch = Date(timeIntervalSince1970: 0)
        createdAt = created ?? updated ?? epoch
        updatedAt = updated ?? created ?? epoch
    }

    /// Encodes all fields (see the lenient decoder above).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(dueDate, forKey: .dueDate)
        try c.encode(isDone, forKey: .isDone)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }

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