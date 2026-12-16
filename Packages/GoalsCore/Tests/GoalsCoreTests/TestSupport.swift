import Foundation

/// Shared deterministic fixtures for GoalsCoreTests (fixed calendars, injected now).
enum T {
    /// Gregorian calendar pinned to Europe/Moscow.
    static let moscow: Calendar = makeCalendar(timeZoneID: "Europe/Moscow")
    /// Gregorian calendar pinned to America/New_York (DST transitions).
    static let newYork: Calendar = makeCalendar(timeZoneID: "America/New_York")

    /// Builds a fixed-timezone Gregorian calendar.
    static func makeCalendar(timeZoneID: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneID)!
        return calendar
    }

    /// Builds an exact local date/time in the given calendar. Whole seconds only (ISO-8601 store precision).
    static func date(
        _ calendar: Calendar,
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int = 12,
        _ minute: Int = 0,
        _ second: Int = 0
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second
        ))!
    }

    /// The fixed "now" used across the suite: 16 Dec 2026, noon, Europe/Moscow.
    static var now: Date { date(moscow, 2026, 12, 16, 12) }

    /// A fresh per-test temporary directory (never the real Library).
    static func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("GoalsCoreTests-\(UUID().uuidString)", isDirectory: true)
    }
}