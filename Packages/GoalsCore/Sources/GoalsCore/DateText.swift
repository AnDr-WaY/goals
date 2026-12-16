import Foundation

/// Calendar-day arithmetic and locale-aware due-date labels.
///
/// This package has no user-facing strings of its own: every label comes
/// from Foundation formatters for the given locale/calendar.
public enum DateText {

    /// Formatter cache (C5): creating a DateFormatter costs ~0.33 ms, so a
    /// 60-goal x 8-entry timeline paid it per label. Formatters are not
    /// thread-safe, so the lock is held across lookup and formatting.
    private static let formatterLock = NSLock()
    private static var formatterCache: [String: DateFormatter] = [:]

    private static func cachedString(key: String, make: () -> DateFormatter, from date: Date) -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        let formatter: DateFormatter
        if let cached = formatterCache[key] {
            formatter = cached
        } else {
            formatter = make()
            formatterCache[key] = formatter
        }
        return formatter.string(from: date)
    }

    private static func cacheKey(_ kind: String, calendar: Calendar, locale: Locale) -> String {
        let a: String = "\(calendar.identifier)"
        let b: String = calendar.timeZone.identifier
        let c: String = locale.identifier
        let parts: [String] = [kind, a, b, c]
        return parts.joined(separator: "|")
    }

    /// Whole calendar days from start of now's day to start of date's day (negative = past). DST-safe.
    ///
    /// Implemented via startOfDay + dateComponents([.day]), so a 23-hour
    /// spring-forward day or a 25-hour fall-back day still counts as exactly
    /// one calendar day.
    public static func dayDistance(
        from now: Date,
        to date: Date,
        calendar: Calendar = .current
    ) -> Int {
        let startNow = calendar.startOfDay(for: now)
        let startDate = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: startNow, to: startDate).day ?? 0
    }

    /// Locale-aware due label (nil for nil date): today/tomorrow/yesterday via Foundation relative named style ("сегодня", "завтра", "вчера"); other days of the current year like "18 дек." / "Dec 18"; other years with the year ("18 дек. 2027 г." / "Dec 18, 2027") — whatever Foundation produces for the locale.
    ///
    /// "Current year" means the year of the injected now in calendar.
    ///
    /// Relative labels: DateFormatter.doesRelativeDateFormatting compares
    /// against the *system* current date and has no API to inject now, so
    /// the target is shifted by the same day offset (d in -1...1) from the
    /// real today in calendar. This yields the correct localized word for
    /// any injected now, not just for the real today. Observed on this
    /// machine (macOS 27.2): ru_RU "Сегодня"/"Завтра"/"Вчера", en_US
    /// "Today"/"Tomorrow"/"Yesterday" (capitalized by Foundation).
    public static func dueLabel(
        for date: Date?,
        now: Date = Date(),
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String? {
        guard let date else { return nil }
        let distance = dayDistance(from: now, to: date, calendar: calendar)

        if distance >= -1 && distance <= 1 {
            let realToday = calendar.startOfDay(for: Date())
            let target = calendar.date(byAdding: .day, value: distance, to: realToday) ?? date
            return cachedString(key: cacheKey("relative", calendar: calendar, locale: locale), make: {
                let formatter = DateFormatter()
                formatter.locale = locale
                formatter.calendar = calendar
                formatter.timeZone = calendar.timeZone
                formatter.doesRelativeDateFormatting = true
                formatter.dateStyle = .medium
                formatter.timeStyle = .none
                return formatter
            }, from: target)
        }

        let template = calendar.isDate(date, equalTo: now, toGranularity: .year)
            ? "dMMM"
            : "dMMMyyyy"
        return cachedString(key: cacheKey(template, calendar: calendar, locale: locale), make: {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = DateFormatter.dateFormat(
                fromTemplate: template,
                options: 0,
                locale: locale
            ) ?? (template == "dMMM" ? "d MMM" : "d MMM yyyy")
            return formatter
        }, from: date)
    }
}