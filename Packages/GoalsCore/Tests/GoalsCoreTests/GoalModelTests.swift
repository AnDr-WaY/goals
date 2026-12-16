import XCTest
import GoalsCore

/// Codable round-trips and GoalList mutation rules (trim / normalize / stamps).
final class GoalModelTests: XCTestCase {

    // MARK: Codable

    /// JSON with sorted keys, pretty printed, ISO-8601 dates — the store's encoder settings.
    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    func testCodableRoundTrip() throws {
        var list = GoalList.empty
        let first = list.add(text: "Alpha", dueDate: T.date(T.moscow, 2026, 12, 20, 15, 30), calendar: T.moscow, now: T.now)
        let second = list.add(text: "Beta", calendar: T.moscow, now: T.date(T.moscow, 2026, 12, 16, 13))
        list.setDone(true, id: second.id, now: T.date(T.moscow, 2026, 12, 16, 14))
        XCTAssertEqual(list.goals.count, 2)
        XCTAssertEqual(list[first.id]?.text, "Alpha")

        let data = try makeEncoder().encode(list)
        let decoded = try makeDecoder().decode(GoalList.self, from: data)
        XCTAssertEqual(decoded, list)
    }

    func testEncodedJSONHasSortedKeys() throws {
        var list = GoalList.empty
        list.add(text: "Alpha", dueDate: T.date(T.moscow, 2026, 12, 20), calendar: T.moscow, now: T.now)
        let json = String(decoding: try makeEncoder().encode(list), as: UTF8.self)

        // Top-level keys are indented by 2 spaces, goal keys by 6; extract each level in order.
        func keys(indentCount: Int) -> [String] {
            json.components(separatedBy: "\n").compactMap { line -> String? in
                let stripped = line.drop(while: { $0 == " " })
                guard line.count - stripped.count == indentCount, stripped.hasPrefix("\"") else { return nil }
                let parts = stripped.split(separator: "\"", omittingEmptySubsequences: false)
                guard parts.count > 1 else { return nil }
                return String(parts[1])
            }
        }
        XCTAssertEqual(keys(indentCount: 2), ["goals", "schemaVersion", "updatedAt"])
        XCTAssertEqual(keys(indentCount: 6), ["createdAt", "dueDate", "id", "isDone", "text", "updatedAt"])
        // Pretty printed (newlines + indentation present).
        XCTAssertTrue(json.contains("\n"))
    }

    func testDecodesJSONWithUnknownFields() throws {
        let json = """
        {
          "schemaVersion" : 1,
          "updatedAt" : "2026-12-16T09:00:00Z",
          "futureTopLevelField" : { "anything" : true },
          "goals" : [
            {
              "id" : "11111111-2222-3333-4444-555555555555",
              "text" : "From future",
              "dueDate" : "2026-12-20T00:00:00Z",
              "isDone" : false,
              "createdAt" : "2026-12-16T09:00:00Z",
              "updatedAt" : "2026-12-16T09:00:00Z",
              "futureGoalField" : 42
            }
          ]
        }
        """
        let decoded = try makeDecoder().decode(GoalList.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.goals.count, 1)
        XCTAssertEqual(decoded.goals.first?.text, "From future")
        XCTAssertEqual(decoded.goals.first?.id.uuidString, "11111111-2222-3333-4444-555555555555")
    }

    func testDecodesSchemaVersion99() throws {
        let json = """
        {
          "schemaVersion" : 99,
          "updatedAt" : "2026-12-16T09:00:00Z",
          "goals" : []
        }
        """
        let decoded = try makeDecoder().decode(GoalList.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.schemaVersion, 99)
        XCTAssertTrue(decoded.goals.isEmpty)
    }

    func testEmptyList() {
        XCTAssertEqual(GoalList.empty.schemaVersion, GoalList.schemaVersion)
        XCTAssertEqual(GoalList.schemaVersion, 1)
        XCTAssertTrue(GoalList.empty.goals.isEmpty)
        XCTAssertNil(GoalList.empty[UUID()])
    }

    // MARK: add / upsert

    func testAddTrimsNormalizesAndStamps() {
        var list = GoalList.empty
        let afternoon = T.date(T.moscow, 2026, 12, 20, 15, 30, 45)
        let goal = list.add(text: "  \n  Buy milk \t ", dueDate: afternoon, calendar: T.moscow, now: T.now)

        XCTAssertEqual(goal.text, "Buy milk")
        XCTAssertEqual(goal.dueDate, T.moscow.startOfDay(for: afternoon))
        XCTAssertEqual(goal.dueDate, T.date(T.moscow, 2026, 12, 20, 0))
        XCTAssertEqual(goal.createdAt, T.now)
        XCTAssertEqual(goal.updatedAt, T.now)
        XCTAssertFalse(goal.isDone)
        XCTAssertEqual(list.goals, [goal])
        XCTAssertEqual(list.updatedAt, T.now)
        XCTAssertEqual(list[goal.id], goal)
    }

    func testAddUndatedKeepsNilDueDate() {
        var list = GoalList.empty
        let goal = list.add(text: "Someday", calendar: T.moscow, now: T.now)
        XCTAssertNil(goal.dueDate)
    }

    func testUpsertExistingKeepsCreatedAtAndStampsUpdatedAt() {
        var list = GoalList.empty
        let original = list.add(text: "Old", dueDate: T.date(T.moscow, 2026, 12, 20), calendar: T.moscow, now: T.now)
        let later = T.date(T.moscow, 2026, 12, 17, 9)
        var replacement = original
        replacement.text = "  New text  "
        replacement.dueDate = T.date(T.moscow, 2026, 12, 25, 18, 45)
        replacement.isDone = true
        replacement.createdAt = T.date(T.moscow, 2020, 1, 1) // must be ignored for an existing id
        replacement.updatedAt = T.date(T.moscow, 2020, 1, 1)

        list.upsert(replacement, calendar: T.moscow, now: later)

        XCTAssertEqual(list.goals.count, 1)
        let stored = list[original.id]!
        XCTAssertEqual(stored.text, "New text")
        XCTAssertEqual(stored.dueDate, T.date(T.moscow, 2026, 12, 25, 0))
        XCTAssertTrue(stored.isDone)
        XCTAssertEqual(stored.createdAt, T.now)
        XCTAssertEqual(stored.updatedAt, later)
        XCTAssertEqual(list.updatedAt, later)
    }

    func testUpsertNewGoalInsertsWithItsCreatedAt() {
        var list = GoalList.empty
        let created = T.date(T.moscow, 2026, 12, 10, 8)
        let incoming = Goal(text: "  Fresh ", dueDate: T.date(T.moscow, 2026, 12, 31, 23, 59), createdAt: created, updatedAt: created)
        list.upsert(incoming, calendar: T.moscow, now: T.now)

        let stored = list[incoming.id]!
        XCTAssertEqual(stored.text, "Fresh")
        XCTAssertEqual(stored.dueDate, T.date(T.moscow, 2026, 12, 31, 0))
        XCTAssertEqual(stored.createdAt, created)
        XCTAssertEqual(stored.updatedAt, T.now)
        XCTAssertEqual(list.updatedAt, T.now)
    }

    // MARK: setDone / toggleDone / remove

    func testSetDoneStampsGoalAndList() {
        var list = GoalList.empty
        let goal = list.add(text: "Task", calendar: T.moscow, now: T.now)
        let later = T.date(T.moscow, 2026, 12, 16, 18)
        list.setDone(true, id: goal.id, now: later)
        XCTAssertEqual(list[goal.id]?.isDone, true)
        XCTAssertEqual(list[goal.id]?.updatedAt, later)
        XCTAssertEqual(list[goal.id]?.createdAt, T.now)
        XCTAssertEqual(list.updatedAt, later)

        let evenLater = T.date(T.moscow, 2026, 12, 16, 19)
        list.setDone(false, id: goal.id, now: evenLater)
        XCTAssertEqual(list[goal.id]?.isDone, false)
        XCTAssertEqual(list.updatedAt, evenLater)
    }

    func testToggleDoneFlipsAndStamps() {
        var list = GoalList.empty
        let goal = list.add(text: "Task", calendar: T.moscow, now: T.now)
        list.toggleDone(id: goal.id, now: T.date(T.moscow, 2026, 12, 16, 13))
        XCTAssertEqual(list[goal.id]?.isDone, true)
        XCTAssertEqual(list[goal.id]?.updatedAt, T.date(T.moscow, 2026, 12, 16, 13))
        list.toggleDone(id: goal.id, now: T.date(T.moscow, 2026, 12, 16, 14))
        XCTAssertEqual(list[goal.id]?.isDone, false)
        XCTAssertEqual(list.updatedAt, T.date(T.moscow, 2026, 12, 16, 14))
    }

    func testMutationsOnMissingIDAreNoOps() {
        var list = GoalList.empty
        let goal = list.add(text: "Task", calendar: T.moscow, now: T.now)
        let before = list.updatedAt
        let bogus = UUID()
        let later = T.date(T.moscow, 2027, 1, 1)
        list.setDone(true, id: bogus, now: later)
        list.toggleDone(id: bogus, now: later)
        XCTAssertNil(list.remove(id: bogus, now: later))
        XCTAssertEqual(list.goals, [goal])
        XCTAssertEqual(list.updatedAt, before)
        XCTAssertEqual(list[goal.id]?.updatedAt, T.now)
    }

    func testRemoveReturnsGoalAndStampsList() {
        var list = GoalList.empty
        let keep = list.add(text: "Keep", calendar: T.moscow, now: T.now)
        let drop = list.add(text: "Drop", calendar: T.moscow, now: T.date(T.moscow, 2026, 12, 16, 13))
        let later = T.date(T.moscow, 2026, 12, 16, 20)
        let removed = list.remove(id: drop.id, now: later)
        XCTAssertEqual(removed, drop)
        XCTAssertEqual(list.goals, [keep])
        XCTAssertNil(list[drop.id])
        XCTAssertEqual(list.updatedAt, later)
    }
}