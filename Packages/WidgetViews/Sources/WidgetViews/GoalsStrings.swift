import Foundation

/// Resolves this package's String Catalog (ru default + en).
///
/// Key pattern (UX spec Section 5.2): the dotted spec keys are used as-is
/// (widget.header, widget.empty.*, widget.all_done(.count), widget.more,
/// goals.count.active, goals.count.overdue, date.none, col.dated,
/// col.undated, row.done.toggle, row.undone.toggle). Plural entries are
/// catalog plural variations: ru one/few/many/other, en one/other.
/// Two extra keys beyond the Section 5.2 table: col.completed (the XL
/// completed caption named in spec Section 2.10) and sample.* /
/// intent.toggle.* for sample data and the intent title.
///
/// Resolution (verified on this toolchain with a scratch probe): for a
/// named plural key, String(localized:bundle:locale:) returns the
/// "%#@value@" token and String(format:locale:arguments:) then selects
/// the correct variation by number and locale (ru 1 просрочена /
/// 2 просрочены / 5 просрочено / 21 просрочена). Bundle.module by itself
/// ignores an explicit locale when choosing a .lproj, so the matching
/// .lproj bundle inside the module bundle is loaded when present; this
/// makes an explicit locale (SampleGoals.snapshot(locale:)) resolve
/// in-process, with Bundle.module as the fallback.
enum GoalsStrings {

    /// Bundle for the locale's language: the matching .lproj bundle inside
    /// Bundle.module when present, else Bundle.module itself.
    static func bundle(for locale: Locale) -> Bundle {
        let language = String(locale.identifier.prefix(2)).lowercased()
        if !language.isEmpty,
           let path = Bundle.module.path(forResource: language, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return .module
    }

    /// Plain (non-plural) catalog string for a key in the given locale.
    static func text(_ key: String, locale: Locale = .current) -> String {
        bundle(for: locale).localizedString(forKey: key, value: nil, table: nil)
    }

    /// "+ N more" footer text (widget.more carries the %lld itself).
    static func more(_ count: Int, locale: Locale = .current) -> String {
        String(format: text("widget.more", locale: locale), locale: locale, arguments: [count])
    }

    /// Active-count phrase with the correct plural variation (goals.count.active).
    static func activeCount(_ count: Int, locale: Locale = .current) -> String {
        let format = String(localized: "goals.count.active", bundle: bundle(for: locale), locale: locale)
        return String(format: format, locale: locale, arguments: [count])
    }

    /// Overdue-count phrase with the correct plural variation (goals.count.overdue).
    static func overdueCount(_ count: Int, locale: Locale = .current) -> String {
        let format = String(localized: "goals.count.overdue", bundle: bundle(for: locale), locale: locale)
        return String(format: format, locale: locale, arguments: [count])
    }

    /// Completed-count phrase with the correct plural variation (widget.all_done.count).
    static func allDoneCount(_ count: Int, locale: Locale = .current) -> String {
        let format = String(localized: "widget.all_done.count", bundle: bundle(for: locale), locale: locale)
        return String(format: format, locale: locale, arguments: [count])
    }
}
