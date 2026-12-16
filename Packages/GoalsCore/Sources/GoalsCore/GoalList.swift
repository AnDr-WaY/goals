import Foundation

/// The whole shared document. JSON, schema-versioned.
///
/// Invariant: a file whose schemaVersion is newer than GoalList.schemaVersion
/// still decodes when its fields are decodable; unknown JSON fields are
/// ignored by the synthesized Codable conformance.
public struct GoalList: Codable, Equatable, Sendable {
    /// Current on-disk schema version written by this build.
    public static let schemaVersion: Int = 1

    /// Schema version of this document instance.
    public var schemaVersion: Int
    /// All goals, in stored (insertion) order. Display order is derived by GoalQueries.
    public var goals: [Goal]
    /// Last-modification timestamp of the list itself.
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, goals, updatedAt
    }

    /// Lenient decoding: missing schemaVersion defaults to the current
    /// version, missing goals to an empty list, and missing updatedAt to
    /// the Unix epoch, so a truncated or hand-edited file still loads.
    /// Unknown keys are ignored.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? GoalList.schemaVersion
        goals = try c.decodeIfPresent([Goal].self, forKey: .goals) ?? []
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date(timeIntervalSince1970: 0)
    }

    /// Encodes all fields (see the lenient decoder above).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(goals, forKey: .goals)
        try c.encode(updatedAt, forKey: .updatedAt)
    }

    /// Creates a list document.
    public init(
        schemaVersion: Int = GoalList.schemaVersion,
        goals: [Goal] = [],
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.goals = goals
        self.updatedAt = updatedAt
    }

    /// An empty list stamped at the Unix epoch (deterministic sentinel for "nothing stored yet").
    public static let empty: GoalList = GoalList(
        schemaVersion: GoalList.schemaVersion,
        goals: [],
        updatedAt: Date(timeIntervalSince1970: 0)
    )

    /// Looks up a goal by identity, or nil when absent.
    public subscript(id: UUID) -> Goal? {
        goals.first { $0.id == id }
    }

    /// Appends a new goal: trims text, normalizes dueDate to start of day, stamps createdAt/updatedAt = now.
    ///
    /// Also stamps the list's updatedAt to now.
    @discardableResult
    public mutating func add(
        text: String,
        dueDate: Date? = nil,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> Goal {
        let goal = Goal(
            text: Self.trimmed(text),
            dueDate: dueDate.map { calendar.startOfDay(for: $0) },
            isDone: false,
            createdAt: now,
            updatedAt: now
        )
        goals.append(goal)
        updatedAt = now
        return goal
    }

    /// Inserts a new goal or replaces the goal with the same id (keeps the stored createdAt); trims, normalizes, stamps updatedAt = now.
    ///
    /// For a replacement the stored createdAt wins over the incoming one;
    /// for an insertion the incoming createdAt is kept. The goal's and the
    /// list's updatedAt are both set to now.
    public mutating func upsert(
        _ goal: Goal,
        calendar: Calendar = .current,
        now: Date = Date()
    ) {
        var normalized = goal
        normalized.text = Self.trimmed(goal.text)
        normalized.dueDate = goal.dueDate.map { calendar.startOfDay(for: $0) }
        normalized.updatedAt = now
        if let index = goals.firstIndex(where: { $0.id == goal.id }) {
            normalized.createdAt = goals[index].createdAt
            goals[index] = normalized
        } else {
            goals.append(normalized)
        }
        updatedAt = now
    }

    /// Sets the done flag for a goal, stamping its updatedAt and the list's updatedAt to now.
    ///
    /// No-op (no stamps) when no goal has id.
    public mutating func setDone(_ isDone: Bool, id: UUID, now: Date = Date()) {
        guard let index = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[index].isDone = isDone
        goals[index].updatedAt = now
        updatedAt = now
    }

    /// Flips the done flag for a goal, stamping its updatedAt and the list's updatedAt to now.
    ///
    /// No-op (no stamps) when no goal has id.
    public mutating func toggleDone(id: UUID, now: Date = Date()) {
        guard let index = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[index].isDone.toggle()
        goals[index].updatedAt = now
        updatedAt = now
    }

    /// Removes a goal by identity, stamps the list's updatedAt to now, and returns the removed goal.
    ///
    /// Returns nil and stamps nothing when no goal has id.
    @discardableResult
    public mutating func remove(id: UUID, now: Date = Date()) -> Goal? {
        guard let index = goals.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = goals.remove(at: index)
        updatedAt = now
        return removed
    }

    /// Trims surrounding whitespace and newlines. Internal normalization shared by the mutators above.
    static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}