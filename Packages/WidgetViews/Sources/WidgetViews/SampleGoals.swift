import Foundation
import GoalsCore

/// Gallery-placeholder snapshot data: realistic goals covering every
/// status (overdue, today, tomorrow, upcoming, undated) plus two done
/// goals, with dates relative to the injected now. Texts come from the
/// package catalog (sample.* keys) so the placeholder looks native in
/// ru and en; date labels are formatted by GoalsCore for the given locale.
public enum SampleGoals {

    /// Builds a snapshot of 7 sample goals (5 active, 2 completed).
    public static func snapshot(now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> GoalSnapshot {
        let startOfToday = calendar.startOfDay(for: now)

        func day(offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: startOfToday) ?? startOfToday
        }

        let goals: [Goal] = [
            Goal(text: GoalsStrings.text("sample.overdue", locale: locale),
                 dueDate: day(offset: -2), isDone: false,
                 createdAt: day(offset: -9), updatedAt: day(offset: -9)),
            Goal(text: GoalsStrings.text("sample.today", locale: locale),
                 dueDate: day(offset: 0), isDone: false,
                 createdAt: day(offset: -3), updatedAt: day(offset: -3)),
            Goal(text: GoalsStrings.text("sample.tomorrow", locale: locale),
                 dueDate: day(offset: 1), isDone: false,
                 createdAt: day(offset: -3), updatedAt: day(offset: -2)),
            Goal(text: GoalsStrings.text("sample.future", locale: locale),
                 dueDate: day(offset: 5), isDone: false,
                 createdAt: day(offset: -2), updatedAt: day(offset: -2)),
            Goal(text: GoalsStrings.text("sample.undated", locale: locale),
                 dueDate: nil, isDone: false,
                 createdAt: day(offset: -1), updatedAt: day(offset: -1)),
            Goal(text: GoalsStrings.text("sample.done1", locale: locale),
                 dueDate: day(offset: -1), isDone: true,
                 createdAt: day(offset: -6), updatedAt: day(offset: -1)),
            Goal(text: GoalsStrings.text("sample.done2", locale: locale),
                 dueDate: nil, isDone: true,
                 createdAt: day(offset: -8), updatedAt: day(offset: -2)),
        ]
        return GoalQueries.snapshot(of: goals, limit: 8, now: now, calendar: calendar, locale: locale)
    }
}
