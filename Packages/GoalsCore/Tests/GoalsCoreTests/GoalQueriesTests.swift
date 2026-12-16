import XCTest
import GoalsCore

/// Sorting, status, DateText (incl. DST and locale labels), and snapshots.
final class GoalQueriesTests: XCTestCase {

    // MARK: Sorting

    func testActiveOrdering() {
        func dated(_ day: Int, createdHour: Int) -> Goal {
            Goal(
                text: "due-\(day)",
                dueDate: T.date(T.moscow, 2026, 12, day),
                createdAt: T.date(T.moscow, 2026, 12, 10, createdHour),
                updatedAt: T.date(T.moscow, 2026, 12, 10, createdHour)
            )
        }
        let overdue3 = dated(13, createdHour: 9)   // -3d from Dec 16
        let today = dated(16, createdHour: 9)
        let tomorrow = dated(17, createdHour: 8)    // earliest createdAt among the two +1d goals
        let plus5 = dated(21, createdHour: 9)
        let plus1 = dated(17, createdHour: 10)      // same due date as tomorrow, created later
        let undatedNewer = Goal(text: "undated-newer", createdAt: T.date(T.moscow, 2026, 12, 15, 9), updatedAt: T.date(T.moscow, 2026, 12, 15, 9))
        let undatedOlder = Goal(text: "undated-older", createdAt: T.date(T.moscow, 2026, 12, 11, 9), updatedAt: T.date(T.moscow, 2026, 12, 11, 9))
        let done = Goal(text: "done", dueDate: T.date(T.moscow, 2026, 12, 13), isDone: true, createdAt: T.date(T.moscow, 2026, 12, 1, 9), updatedAt: T.date(T.moscow, 2026, 12, 15, 9))

        // Spec input order: overdue(-3d), today, tomorrow, +5d, +1d, undated(newer), undated(older), done.
        let input = [overdue3, today, tomorrow, plus5, plus1, undatedNewer, undatedOlder, done]
        let active = GoalQueries.active(input, now: T.now, calendar: T.moscow)
        // Expected: [-3d, today, tomorrow, +1d, +5d, undated(newer), undated(older)]
        XCTAssertEqual(active.map { $0.id }, [overdue3.id, today.id, tomorrow.id, plus1.id, plus5.id, undatedNewer.id, undatedOlder.id])
    }

    func testCompletedOrderingByUpdatedAtDescending() {
        let oldest = Goal(text: "oldest-done", isDone: true, createdAt: T.date(T.moscow, 2026, 12, 1), updatedAt: T.date(T.moscow, 2026, 12, 12, 9))
        let newest = Goal(text: "newest-done", isDone: true, createdAt: T.date(T.moscow, 2026, 12, 1), updatedAt: T.date(T.moscow, 2026, 12, 15, 9))
        let middle = Goal(text: "middle-done", isDone: true, createdAt: T.date(T.moscow, 2026, 12, 1), updatedAt: T.date(T.moscow, 2026, 12, 14, 9))
        let active = Goal(text: "active", updatedAt: T.date(T.moscow, 2026, 12, 16, 9))
        let completed = GoalQueries.completed([oldest, active, middle, newest])
        XCTAssertEqual(completed.map { $0.id }, [newest.id, middle.id, oldest.id])
    }

    // MARK: status

    func testStatusCases() {
        func goal(due: Date?, done: Bool = false) -> Goal {
            Goal(text: "g", dueDate: due, isDone: done, createdAt: T.now, updatedAt: T.now)
        }
        XCTAssertEqual(GoalQueries.status(of: goal(due: nil), now: T.now, calendar: T.moscow), .undated)
        XCTAssertEqual(GoalQueries.status(of: goal(due: T.date(T.moscow, 2026, 12, 15)), now: T.now, calendar: T.moscow), .overdue(days: 1))
        XCTAssertEqual(GoalQueries.status(of: goal(due: T.date(T.moscow, 2026, 12, 13)), now: T.now, calendar: T.moscow), .overdue(days: 3))
        XCTAssertEqual(GoalQueries.status(of: goal(due: T.date(T.moscow, 2026, 12, 16)), now: T.now, calendar: T.moscow), .today)
        XCTAssertEqual(GoalQueries.status(of: goal(due: T.date(T.moscow, 2026, 12, 17)), now: T.now, calendar: T.moscow), .tomorrow)
        XCTAssertEqual(GoalQueries.status(of: goal(due: T.date(T.moscow, 2026, 12, 18)), now: T.now, calendar: T.moscow), .upcoming(days: 2))
        XCTAssertEqual(GoalQueries.status(of: goal(due: T.date(T.moscow, 2026, 12, 23)), now: T.now, calendar: T.moscow), .upcoming(days: 7))
        // Status does not depend on isDone.
        XCTAssertEqual(GoalQueries.status(of: goal(due: T.date(T.moscow, 2026, 12, 16), done: true), now: T.now, calendar: T.moscow), .today)
    }

    func testStatusBoundaryEndOfTodayIsStillToday() {
        let goal = Goal(text: "g", dueDate: T.date(T.moscow, 2026, 12, 16, 23, 59, 59), createdAt: T.now, updatedAt: T.now)
        XCTAssertEqual(GoalQueries.status(of: goal, now: T.date(T.moscow, 2026, 12, 16, 0, 0, 1), calendar: T.moscow), .today)
        XCTAssertEqual(GoalQueries.status(of: goal, now: T.date(T.moscow, 2026, 12, 16, 23, 59, 59), calendar: T.moscow), .today)
        // One minute past midnight the same due timestamp is yesterday => overdue by 1.
        XCTAssertEqual(GoalQueries.status(of: goal, now: T.date(T.moscow, 2026, 12, 17, 0, 0, 0), calendar: T.moscow), .overdue(days: 1))
    }

    // MARK: DateText.dayDistance + DST

    func testDayDistancePositiveZeroNegative() {
        XCTAssertEqual(DateText.dayDistance(from: T.now, to: T.date(T.moscow, 2026, 12, 16, 23, 59), calendar: T.moscow), 0)
        XCTAssertEqual(DateText.dayDistance(from: T.now, to: T.date(T.moscow, 2026, 12, 20), calendar: T.moscow), 4)
        XCTAssertEqual(DateText.dayDistance(from: T.now, to: T.date(T.moscow, 2026, 12, 13), calendar: T.moscow), -3)
        XCTAssertEqual(DateText.dayDistance(from: T.date(T.moscow, 2026, 12, 31, 23), to: T.date(T.moscow, 2027, 1, 1, 0, 30), calendar: T.moscow), 1)
    }

    func testDayDistanceAcrossSpringForwardDST() {
        // America/New_York 2026-03-08: clocks jump 02:00 -> 03:00 (23-hour day). Mar 8 00:30 -> Mar 9 00:30 is 1 calendar day.
        let from = T.date(T.newYork, 2026, 3, 8, 0, 30)
        let to = T.date(T.newYork, 2026, 3, 9, 0, 30)
        XCTAssertEqual(DateText.dayDistance(from: from, to: to, calendar: T.newYork), 1)
        XCTAssertEqual(DateText.dayDistance(from: to, to: from, calendar: T.newYork), -1)
        let goal = Goal(text: "dst", dueDate: T.date(T.newYork, 2026, 3, 9), createdAt: from, updatedAt: from)
        XCTAssertEqual(GoalQueries.status(of: goal, now: from, calendar: T.newYork), .tomorrow)
    }

    func testDayDistanceAcrossFallBackDST() {
        // America/New_York 2026-11-01: clocks fall back (25-hour day). Nov 1 00:30 -> Nov 2 00:30 is 1 calendar day.
        let from = T.date(T.newYork, 2026, 11, 1, 0, 30)
        let to = T.date(T.newYork, 2026, 11, 2, 0, 30)
        XCTAssertEqual(DateText.dayDistance(from: from, to: to, calendar: T.newYork), 1)
    }

    // MARK: dueLabel — literals observed from Foundation on this machine (macOS 27.2.1, Xcode 27.3)

    func testDueLabelRussian() {
        let locale = Locale(identifier: "ru_RU")
        func label(_ date: Date?) -> String? {
            DateText.dueLabel(for: date, now: T.now, calendar: T.moscow, locale: locale)
        }
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 16)), "Сегодня")
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 17)), "Завтра")
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 15)), "Вчера") // overdue by exactly 1 day
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 18)), "18 дек.")
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 14)), "14 дек.") // overdue by 2+ days -> plain date
        XCTAssertEqual(label(T.date(T.moscow, 2027, 12, 18)), "18 дек. 2027\u{202F}г.")
        XCTAssertNil(label(nil))
    }

    func testDueLabelEnglish() {
        let locale = Locale(identifier: "en_US")
        func label(_ date: Date?) -> String? {
            DateText.dueLabel(for: date, now: T.now, calendar: T.moscow, locale: locale)
        }
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 16)), "Today")
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 17)), "Tomorrow")
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 15)), "Yesterday")
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 18)), "Dec 18")
        XCTAssertEqual(label(T.date(T.moscow, 2026, 12, 14)), "Dec 14")
        XCTAssertEqual(label(T.date(T.moscow, 2027, 12, 18)), "Dec 18, 2027")
        XCTAssertNil(label(nil))
    }

    func testDueLabelRespectsInjectedNowNotRealToday() {
        // Real today on the test machine is 2026-12-16; an injected now in 2027 must
        // still label its own today/tomorrow as relative words (shifted-formatter path).
        let januaryNow = T.date(T.moscow, 2027, 1, 10, 12)
        let ru = Locale(identifier: "ru_RU")
        XCTAssertEqual(
            DateText.dueLabel(for: T.date(T.moscow, 2027, 1, 10), now: januaryNow, calendar: T.moscow, locale: ru),
            "Сегодня"
        )
        XCTAssertEqual(
            DateText.dueLabel(for: T.date(T.moscow, 2027, 1, 11), now: januaryNow, calendar: T.moscow, locale: ru),
            "Завтра"
        )
        XCTAssertEqual(
            DateText.dueLabel(for: T.date(T.moscow, 2027, 1, 9), now: januaryNow, calendar: T.moscow, locale: ru),
            "Вчера"
        )
        // Same-year (of injected now) date omits the year even in a different year than real today.
        XCTAssertEqual(
            DateText.dueLabel(for: T.date(T.moscow, 2027, 12, 18), now: januaryNow, calendar: T.moscow, locale: ru),
            "18 дек."
        )
    }

    // MARK: viewItem + snapshot

    func testViewItemFields() {
        let done = Goal(text: "Done thing", dueDate: T.date(T.moscow, 2026, 12, 16), isDone: true, createdAt: T.now, updatedAt: T.now)
        let item = GoalQueries.viewItem(for: done, now: T.now, calendar: T.moscow, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(item.id, done.id)
        XCTAssertEqual(item.text, "Done thing")
        XCTAssertTrue(item.isDone)
        XCTAssertEqual(item.status, .today)
        XCTAssertEqual(item.dateLabel, "Today")

        let undated = Goal(text: "No date", createdAt: T.now, updatedAt: T.now)
        let undatedItem = GoalQueries.viewItem(for: undated, now: T.now, calendar: T.moscow, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(undatedItem.status, .undated)
        XCTAssertNil(undatedItem.dateLabel)
        XCTAssertFalse(undatedItem.isDone)
    }

    func testSnapshotRespectsLimitButCountsIgnoreIt() {
        var goals: [Goal] = []
        // 10 active: 2 overdue + 8 upcoming in ascending due-date order from Dec 16.
        for offset in [-2, -1, 0, 1, 2, 3, 4, 5, 6, 7] {
            let due = T.moscow.date(byAdding: .day, value: offset, to: T.date(T.moscow, 2026, 12, 16))!
            goals.append(Goal(text: "active-\(offset)", dueDate: due, createdAt: T.now, updatedAt: T.now))
        }
        // 3 completed, most recently updated first expected.
        for i in 0..<3 {
            goals.append(Goal(
                text: "done-\(i)", dueDate: T.date(T.moscow, 2026, 12, 16), isDone: true,
                createdAt: T.now, updatedAt: T.date(T.moscow, 2026, 12, 14 + i, 9)
            ))
        }

        let snapshot = GoalQueries.snapshot(of: goals, limit: 2, now: T.now, calendar: T.moscow, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(snapshot.generatedAt, T.now)
        XCTAssertEqual(snapshot.upcoming.count, 2)
        XCTAssertEqual(snapshot.completed.count, 2)
        XCTAssertEqual(snapshot.activeCount, 10)
        XCTAssertEqual(snapshot.completedCount, 3)
        XCTAssertEqual(snapshot.overdueCount, 2)
        XCTAssertFalse(snapshot.isEmpty)
        // Overdue first in display order.
        XCTAssertEqual(snapshot.upcoming.first?.status, .overdue(days: 2))
        XCTAssertEqual(snapshot.upcoming.last?.status, .overdue(days: 1))
        // Completed: most recently updated first.
        XCTAssertEqual(snapshot.completed.map { $0.text }, ["done-2", "done-1"])

        let defaultLimit = GoalQueries.snapshot(of: goals, now: T.now, calendar: T.moscow, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(defaultLimit.upcoming.count, 8)
        XCTAssertEqual(defaultLimit.completed.count, 3)
    }

    func testSnapshotEmpty() {
        let snapshot = GoalQueries.snapshot(of: [], limit: 8, now: T.now, calendar: T.moscow)
        XCTAssertTrue(snapshot.isEmpty)
        XCTAssertEqual(snapshot.activeCount, 0)
        XCTAssertEqual(snapshot.completedCount, 0)
        XCTAssertEqual(snapshot.overdueCount, 0)
        XCTAssertTrue(snapshot.upcoming.isEmpty)
        XCTAssertTrue(snapshot.completed.isEmpty)
        XCTAssertEqual(snapshot.generatedAt, T.now)
    }

    func testSnapshotLimitZeroKeepsCountsAndIsNotEmpty() {
        let goals = [Goal(text: "only", createdAt: T.now, updatedAt: T.now)]
        let snapshot = GoalQueries.snapshot(of: goals, limit: 0, now: T.now, calendar: T.moscow)
        XCTAssertTrue(snapshot.upcoming.isEmpty)
        XCTAssertEqual(snapshot.activeCount, 1)
        XCTAssertFalse(snapshot.isEmpty)
    }
}