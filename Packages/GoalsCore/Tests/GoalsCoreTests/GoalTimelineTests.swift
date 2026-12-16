import XCTest
@testable import GoalsCore

final class GoalTimelineTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        c.locale = Locale(identifier: "en_US")
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func goal(text: String, due: Date?, done: Bool = false) -> Goal {
        Goal(text: text, dueDate: due, isDone: done, createdAt: date(2026, 1, 1), updatedAt: date(2026, 1, 1))
    }

    func testEightEntriesDefault() {
        let entries = GoalTimeline.entries(goals: [], now: date(2026, 12, 16, 15), calendar: calendar, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(entries.count, 8)
        XCTAssertEqual(entries.first?.date, date(2026, 12, 16, 15))
    }

    func testSuccessiveMidnights() {
        let now = date(2026, 12, 16, 15)
        let entries = GoalTimeline.entries(goals: [], now: now, calendar: calendar)
        for entry in entries.dropFirst() {
            XCTAssertEqual(entry.date, calendar.startOfDay(for: entry.date))
        }
        for i in 1..<entries.count {
            XCTAssertEqual(entries[i].date, calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: entries[i - 1].date)))
        }
    }

    func testSpringForwardDayIs23Hours() {
        // 2026-03-08 is the US spring-forward day in America/New_York.
        let now = date(2026, 3, 7, 12)
        let entries = GoalTimeline.entries(goals: [], now: now, calendar: calendar, days: 3)
        XCTAssertEqual(entries.count, 4)
        XCTAssertEqual(entries[1].date, date(2026, 3, 8, 0))
        XCTAssertEqual(entries[2].date, date(2026, 3, 9, 0))
        XCTAssertEqual(entries[2].date.timeIntervalSince(entries[1].date), 23 * 3600, accuracy: 1)
    }

    func testTomorrowBecomesTodayAtNextMidnight() {
        let now = date(2026, 12, 16, 15)
        let due = calendar.startOfDay(for: date(2026, 12, 17))
        let entries = GoalTimeline.entries(goals: [goal(text: "Soon", due: due)], now: now, calendar: calendar)
        XCTAssertEqual(entries[0].snapshot.upcoming.first?.status, .tomorrow)
        XCTAssertEqual(entries[1].snapshot.upcoming.first?.status, .today)
        XCTAssertEqual(entries[2].snapshot.upcoming.first?.status, .overdue(days: 1))
    }

    func testEmptyGoalsYieldEmptySnapshots() {
        let entries = GoalTimeline.entries(goals: [], now: date(2026, 12, 16), calendar: calendar)
        XCTAssertEqual(entries.count, 8)
        XCTAssertTrue(entries.allSatisfy { $0.snapshot.isEmpty })
    }

    func testLimitAndDaysAreHonoured() {
        let goals = (0..<20).map { goal(text: "G\($0)", due: date(2026, 12, 20)) }
        let entries = GoalTimeline.entries(goals: goals, now: date(2026, 12, 16), calendar: calendar, limit: 3, days: 2)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries[0].snapshot.upcoming.count, 3)
        XCTAssertEqual(entries[0].snapshot.activeCount, 20)
    }
}

final class LenientDecodingTests: XCTestCase {

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    func testGoalListMissingAllOptionalFields() throws {
        let json = "{\"goals\":[{\"id\":\"11111111-2222-3333-4444-555555555555\",\"text\":\"Bare\"}]}"
        let decoded = try decoder.decode(GoalList.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.schemaVersion, GoalList.schemaVersion)
        XCTAssertEqual(decoded.updatedAt, Date(timeIntervalSince1970: 0))
        XCTAssertEqual(decoded.goals.count, 1)
        XCTAssertEqual(decoded.goals.first?.isDone, false)
        XCTAssertNil(decoded.goals.first?.dueDate)
        XCTAssertEqual(decoded.goals.first?.createdAt, Date(timeIntervalSince1970: 0))
        XCTAssertEqual(decoded.goals.first?.updatedAt, Date(timeIntervalSince1970: 0))
    }

    func testGoalMissingTimestampsFallsBackToEachOther() throws {
        let json = "{\"schemaVersion\":1,\"updatedAt\":\"2026-12-16T10:00:00Z\",\"goals\":[{\"id\":\"11111111-2222-3333-4444-555555555555\",\"text\":\"One stamp\",\"createdAt\":\"2026-12-15T10:00:00Z\"}]}"
        let decoded = try decoder.decode(GoalList.self, from: Data(json.utf8))
        let g = try XCTUnwrap(decoded.goals.first)
        let expected = ISO8601DateFormatter().date(from: "2026-12-15T10:00:00Z")
        XCTAssertEqual(g.createdAt, expected)
        XCTAssertEqual(g.updatedAt, g.createdAt)
    }

    func testUnknownKeysStillIgnoredAndEncodingRoundTrips() throws {
        let json = "{\"schemaVersion\":1,\"futureField\":true,\"updatedAt\":\"2026-12-16T10:00:00Z\",\"goals\":[{\"id\":\"11111111-2222-3333-4444-555555555555\",\"text\":\"Future\",\"brandNew\":123}]}"
        let decoded = try decoder.decode(GoalList.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.goals.first?.text, "Future")
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let roundTrip = try decoder.decode(GoalList.self, from: enc.encode(decoded))
        XCTAssertEqual(roundTrip, decoded)
    }
}