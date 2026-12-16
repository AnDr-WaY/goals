import Foundation
import GoalsCore
import XCTest
@testable import WidgetViews

/// Repo-relative paths derived from this file's location, shared with the
/// snapshot tests in the same module.
enum WidgetViewsTestPaths {
    /// .../Packages/WidgetViews (this file lives in Tests/WidgetViewsTests).
    static var packageRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        url = url.deletingLastPathComponent()
        url = url.deletingLastPathComponent()
        url = url.deletingLastPathComponent()
        return url
    }

    /// .../Widgets (package root is Packages/WidgetViews below the repo root).
    static var repoRoot: URL {
        packageRoot
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// build/snapshots/widget under the repo root.
    static var snapshotDir: URL {
        repoRoot.appendingPathComponent("build/snapshots/widget", isDirectory: true)
    }

    /// The package String Catalog source file.
    static var catalogFile: URL {
        packageRoot
            .appendingPathComponent("Sources/WidgetViews/Resources", isDirectory: true)
            .appendingPathComponent("Localizable.xcstrings")
    }
}

/// Unit tests: intent persistence, sample coverage, layout math, plural
/// resolution in-process, and catalog JSON structure.
final class WidgetViewsTests: XCTestCase {

    // MARK: - Shared fixtures

    private var calendar: Calendar {
        Calendar(identifier: .gregorian)
    }

    private var fixedNow: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12)) ?? Date()
    }

    private func makeItem(_ text: String, status: GoalStatus, isDone: Bool = false, dateLabel: String? = nil) -> GoalViewItem {
        GoalViewItem(id: UUID(), text: text, isDone: isDone, status: status, dateLabel: dateLabel)
    }

    private func snapshot(upcoming: [GoalViewItem], completed: [GoalViewItem], activeCount: Int, overdueCount: Int = 0) -> GoalSnapshot {
        GoalSnapshot(
            generatedAt: fixedNow,
            upcoming: upcoming,
            completed: completed,
            activeCount: activeCount,
            completedCount: completed.count,
            overdueCount: overdueCount
        )
    }

    // MARK: - ToggleGoalDoneIntent

    func testIntentPerformTogglesAndPersistsToDisk() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetViewsTests-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let location = StoreLocation.applicationSupport(directory: dir.path)
        let store = GoalFileStore(location: location, fileName: "goals.json")

        var list = GoalList()
        let goal = list.add(text: "Task one", dueDate: nil, calendar: calendar, now: fixedNow)
        try store.save(list)

        let originalProvider = ToggleGoalDoneIntent.storeProvider
        defer { ToggleGoalDoneIntent.storeProvider = originalProvider }
        ToggleGoalDoneIntent.storeProvider = { store }

        _ = try await ToggleGoalDoneIntent(goalID: goal.id).perform()
        let afterFirst = GoalFileStore(location: location, fileName: "goals.json").load()
        XCTAssertEqual(afterFirst[goal.id]?.isDone, true, "first toggle must persist done=true to disk")

        _ = try await ToggleGoalDoneIntent(goalID: goal.id).perform()
        let afterSecond = GoalFileStore(location: location, fileName: "goals.json").load()
        XCTAssertEqual(afterSecond[goal.id]?.isDone, false, "second toggle must persist done=false to disk")
    }

    // MARK: - SampleGoals

    func testSampleGoalsCoverAllStatuses() {
        let ru = Locale(identifier: "ru_RU")
        let snap = SampleGoals.snapshot(now: fixedNow, calendar: calendar, locale: ru)
        XCTAssertEqual(snap.activeCount, 5)
        XCTAssertEqual(snap.completedCount, 2)
        XCTAssertEqual(snap.overdueCount, 1)
        XCTAssertEqual(snap.upcoming.count, 5)
        XCTAssertEqual(snap.completed.count, 2)

        let statuses = snap.upcoming.map { $0.status }
        XCTAssertTrue(statuses.contains { if case .overdue = $0 { return true }; return false }, "needs an overdue goal")
        XCTAssertTrue(statuses.contains(.today), "needs a today goal")
        XCTAssertTrue(statuses.contains(.tomorrow), "needs a tomorrow goal")
        XCTAssertTrue(statuses.contains { if case .upcoming = $0 { return true }; return false }, "needs a future goal")
        XCTAssertTrue(statuses.contains(.undated), "needs an undated goal")
        XCTAssertTrue(snap.completed.allSatisfy { $0.isDone })

        // Texts resolved from the catalog, not left as raw keys.
        for item in snap.upcoming + snap.completed {
            XCTAssertFalse(item.text.isEmpty)
            XCTAssertFalse(item.text.hasPrefix("sample."), "unresolved catalog key leaked")
        }

        // The explicit locale drives the sample texts (ru vs en lproj).
        let en = SampleGoals.snapshot(now: fixedNow, calendar: calendar, locale: Locale(identifier: "en_US"))
        if let ruFirst = snap.upcoming.first, let enFirst = en.upcoming.first {
            XCTAssertNotEqual(ruFirst.text, enFirst.text)
        }
        // Date labels come from GoalsCore for the requested locale.
        XCTAssertNotEqual(
            snap.upcoming.first(where: { $0.status == .today })?.dateLabel,
            en.upcoming.first(where: { $0.status == .today })?.dateLabel
        )
    }

    // MARK: - Layout math

    func testFooterMoreCountMath() {
        XCTAssertEqual(GoalsLayout.moreCount(activeCount: 10, rowsShown: 3), 7)
        XCTAssertEqual(GoalsLayout.moreCount(activeCount: 3, rowsShown: 3), 0)
        XCTAssertEqual(GoalsLayout.moreCount(activeCount: 2, rowsShown: 5), 0)
        XCTAssertEqual(GoalsLayout.moreCount(activeCount: 0, rowsShown: 0), 0)
    }

    func testLargeCompletedRowsShownEvenWhenFiveOrMoreActive() {
        // UX spec addendum 2026-12-16: completed rows show whenever any exist,
        // not only while fewer than 5 are active.
        let completed = [makeItem("done a", status: .today, isDone: true), makeItem("done b", status: .undated, isDone: true), makeItem("done c", status: .undated, isDone: true)]
        let busy = snapshot(upcoming: [], completed: completed, activeCount: 6)
        XCTAssertEqual(GoalsLayout.largeCompletedRows(busy).map { $0.text }, ["done a", "done b"])
        let calm = snapshot(upcoming: [], completed: completed, activeCount: 4)
        XCTAssertEqual(GoalsLayout.largeCompletedRows(calm).map { $0.text }, ["done a", "done b"])
    }

    func testExtraLargeSplitDatedVsUndated() {
        let dated: [GoalViewItem] = [.overdue(days: 2), .today, .tomorrow, .upcoming(days: 3), .upcoming(days: 4), .overdue(days: 1), .upcoming(days: 9), .today, .upcoming(days: 12), .tomorrow]
            .enumerated().map { makeItem("dated " + String($0.offset), status: $0.element) }
        let undated: [GoalViewItem] = (0..<6).map { makeItem("undated " + String($0), status: .undated) }
        let snap = snapshot(upcoming: dated + undated, completed: [], activeCount: 16)
        let split = GoalsLayout.extraLargeSplit(snap)
        XCTAssertEqual(split.dated.count, 8, "dated column caps at 8")
        XCTAssertEqual(split.undated.count, 4, "undated column caps at 4")
        XCTAssertTrue(split.dated.allSatisfy { $0.status != .undated })
        XCTAssertTrue(split.undated.allSatisfy { $0.status == .undated })
        XCTAssertEqual(GoalsLayout.moreCount(activeCount: 16, rowsShown: split.dated.count + split.undated.count), 4)
    }

    func testLargeFooterDroppedOnlyAtFullStack() {
        // Calibrated 344x344 macOS frame: 6 upcoming + completed rows fill
        // the 320 pt content budget, so the footer yields; other stacks keep it.
        XCTAssertFalse(GoalsLayout.largeFooterVisible(moreCount: 7, upcomingShown: 6, completedShown: 2))
        XCTAssertTrue(GoalsLayout.largeFooterVisible(moreCount: 1, upcomingShown: 6, completedShown: 0))
        XCTAssertTrue(GoalsLayout.largeFooterVisible(moreCount: 2, upcomingShown: 5, completedShown: 2))
        XCTAssertFalse(GoalsLayout.largeFooterVisible(moreCount: 0, upcomingShown: 3, completedShown: 0))
    }

    func testExtraLargeFooterDroppedOnlyAtFullColumns() {
        // Calibrated 704x344 macOS frame: dated column at its 8-row cap, or
        // right column 4 undated + 3 completed beside dated rows, fills the
        // 320 pt content budget; undated-only (wide left column) keeps it.
        XCTAssertFalse(GoalsLayout.extraLargeFooterVisible(moreCount: 1, datedShown: 8, undatedShown: 4, completedShown: 3))
        XCTAssertFalse(GoalsLayout.extraLargeFooterVisible(moreCount: 3, datedShown: 2, undatedShown: 4, completedShown: 3))
        XCTAssertTrue(GoalsLayout.extraLargeFooterVisible(moreCount: 1, datedShown: 0, undatedShown: 4, completedShown: 2))
        XCTAssertTrue(GoalsLayout.extraLargeFooterVisible(moreCount: 2, datedShown: 4, undatedShown: 1, completedShown: 2))
        XCTAssertFalse(GoalsLayout.extraLargeFooterVisible(moreCount: 0, datedShown: 4, undatedShown: 1, completedShown: 0))
    }

    // MARK: - Plural resolution (in-process, explicit locales)

    func testRussianPluralFormsAreCorrectAndDistinct() {
        let ru = Locale(identifier: "ru_RU")
        let numbers = [1, 2, 5, 21]
        let overdue = numbers.map { GoalsStrings.overdueCount($0, locale: ru) }
        XCTAssertEqual(Set(overdue).count, 4, "1/2/5/21 overdue forms must differ: \(overdue)")
        for (n, text) in zip(numbers, overdue) {
            XCTAssertTrue(text.hasPrefix(String(n) + " "), "form must start with the number: \(text)")
        }
        // Word endings extracted from the resolved strings themselves:
        // 1 and 21 share the one-form, 2 is few, 5 is many.
        let endings = overdue.map { $0.split(separator: " ").last.map(String.init) ?? "" }
        XCTAssertEqual(endings[0], endings[3], "1 and 21 share the one-form ending")
        XCTAssertNotEqual(endings[0], endings[1])
        XCTAssertNotEqual(endings[1], endings[2])
        XCTAssertNotEqual(endings[0], endings[2])

        let active = [1, 2, 5].map { GoalsStrings.activeCount($0, locale: ru) }
        XCTAssertEqual(Set(active).count, 3)
        let done = [1, 2, 5].map { GoalsStrings.allDoneCount($0, locale: ru) }
        XCTAssertEqual(Set(done).count, 3)
    }

    func testEnglishPluralFormsResolve() {
        let en = Locale(identifier: "en_US")
        let one = GoalsStrings.overdueCount(1, locale: en)
        let many = GoalsStrings.overdueCount(5, locale: en)
        XCTAssertTrue(one.hasSuffix("overdue"), one)
        XCTAssertTrue(many.hasSuffix("overdue"), many)
        XCTAssertNotEqual(one, many)
        XCTAssertNotEqual(one, GoalsStrings.overdueCount(1, locale: Locale(identifier: "ru_RU")))
    }

    // MARK: - Catalog JSON structure

    func testCatalogJSONPluralVariationsStructure() throws {
        let data = try Data(contentsOf: WidgetViewsTestPaths.catalogFile)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])

        func pluralValues(_ key: String, _ lang: String) throws -> [String: String] {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], "missing key " + key)
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any])
            let localized = try XCTUnwrap(localizations[lang] as? [String: Any], key + " missing " + lang)
            let variations = try XCTUnwrap(localized["variations"] as? [String: Any], key + "/" + lang + " missing variations")
            let plural = try XCTUnwrap(variations["plural"] as? [String: Any], key + "/" + lang + " missing plural variations")
            var values: [String: String] = [:]
            for (category, raw) in plural {
                let categoryDict = try XCTUnwrap(raw as? [String: Any])
                let unit = try XCTUnwrap(categoryDict["stringUnit"] as? [String: Any])
                values[category] = try XCTUnwrap(unit["value"] as? String)
            }
            return values
        }

        for key in ["goals.count.active", "goals.count.overdue", "widget.all_done.count"] {
            let ruValues = try pluralValues(key, "ru")
            XCTAssertEqual(Set(ruValues.keys), ["one", "few", "many", "other"], key + " ru categories")
            let enValues = try pluralValues(key, "en")
            XCTAssertEqual(Set(enValues.keys), ["one", "other"], key + " en categories")
            // one/few/many word forms are pairwise distinct in ru.
            XCTAssertNotEqual(ruValues["one"], ruValues["few"], key)
            XCTAssertNotEqual(ruValues["one"], ruValues["many"], key)
            XCTAssertNotEqual(ruValues["few"], ruValues["many"], key)
            for value in Array(ruValues.values) + Array(enValues.values) {
                XCTAssertTrue(value.contains("%lld"), key + " value must carry the number: " + value)
            }
        }

        // Every entry carries non-empty ru and en localizations.
        for (key, raw) in strings {
            let entry = try XCTUnwrap(raw as? [String: Any])
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            for lang in ["ru", "en"] {
                let localized = try XCTUnwrap(localizations[lang] as? [String: Any], key + " missing " + lang)
                let hasText = localized["stringUnit"] != nil || localized["variations"] != nil
                XCTAssertTrue(hasText, key + "/" + lang + " has no stringUnit or variations")
            }
        }
    }
}
