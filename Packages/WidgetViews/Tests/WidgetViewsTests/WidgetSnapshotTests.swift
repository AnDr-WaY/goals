import Foundation
import GoalsCore
import SwiftUI
import XCTest
@testable import WidgetViews

#if os(macOS)
import AppKit

/// Renders a view to PNG bytes at 2x using the verified ImageRenderer
/// recipe (tech doc Q6): @MainActor, scale set before reading nsImage,
/// explicit frame, TIFF -> NSBitmapImageRep -> PNG.
@MainActor
private func renderPNG<V: View>(_ view: V) -> (data: Data, pixelsWide: Int, pixelsHigh: Int)? {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let image = renderer.nsImage,
          let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        return nil
    }
    return (png, rep.pixelsWide, rep.pixelsHigh)
}

/// PNG snapshot renders for every size x state x scheme, written under
/// build/snapshots/widget in the repo at the measured macOS frames below.
///
/// Measured macOS widget frames in points (Q1 calibrated 2026-12-16 from
/// chronod file names on macOS 27.2.1). iOS stand-ins kept only as a
/// comment: small 170x170, medium 364x170, large 364x382, extraLarge 795x379.
private enum MacOSSnapshotFrame {
    static let smallWidth: CGFloat = 164
    static let smallHeight: CGFloat = 164
    static let mediumWidth: CGFloat = 344
    static let mediumHeight: CGFloat = 164
    static let largeWidth: CGFloat = 344
    static let largeHeight: CGFloat = 344
    static let extraLargeWidth: CGFloat = 704
    static let extraLargeHeight: CGFloat = 344
}

final class WidgetSnapshotTests: XCTestCase {

    private var calendar: Calendar { Calendar(identifier: .gregorian) }

    private var fixedNow: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12)) ?? Date()
    }

    private var ruLocale: Locale { Locale(identifier: "ru_RU") }

    private enum State: String, CaseIterable {
        case populated, longText, empty, allDone, manyOverdue, dense, undatedOnly
    }

    private func day(_ offset: Int) -> Date {
        let start = calendar.startOfDay(for: fixedNow)
        return calendar.date(byAdding: .day, value: offset, to: start) ?? start
    }

    private func goal(_ text: String, offset: Int?, done: Bool = false, createdOffset: Int = -3, updatedOffset: Int? = nil) -> Goal {
        Goal(
            text: text,
            dueDate: offset.map { day($0) },
            isDone: done,
            createdAt: day(createdOffset),
            updatedAt: day(updatedOffset ?? createdOffset)
        )
    }

    private func snapshot(for state: State) -> GoalSnapshot {
        switch state {
        case .populated:
            return SampleGoals.snapshot(now: fixedNow, calendar: calendar, locale: ruLocale)
        case .longText:
            let long = String(repeating: "abcdefghij ", count: 8).trimmingCharacters(in: .whitespaces)
            let goals = [
                goal(long, offset: -1, createdOffset: -4),
                goal("Short task", offset: 0, createdOffset: -2),
                goal("Another idea", offset: nil, createdOffset: -1),
            ]
            return GoalQueries.snapshot(of: goals, limit: 20, now: fixedNow, calendar: calendar, locale: ruLocale)
        case .empty:
            return GoalQueries.snapshot(of: [], limit: 20, now: fixedNow, calendar: calendar, locale: ruLocale)
        case .allDone:
            let goals = [
                goal("Finished one", offset: -1, done: true, createdOffset: -5, updatedOffset: -1),
                goal("Finished two", offset: nil, done: true, createdOffset: -4, updatedOffset: -2),
                goal("Finished three", offset: 2, done: true, createdOffset: -6, updatedOffset: -3),
            ]
            return GoalQueries.snapshot(of: goals, limit: 20, now: fixedNow, calendar: calendar, locale: ruLocale)
        case .manyOverdue:
            var goals: [Goal] = (1...5).map { goal("Overdue task " + String($0), offset: -$0, createdOffset: -10) }
            goals.append(goal("Due tomorrow", offset: 1, createdOffset: -1))
            return GoalQueries.snapshot(of: goals, limit: 20, now: fixedNow, calendar: calendar, locale: ruLocale)
        case .dense:
            // Maximum density for every family (XL: 8 dated + 4 undated + 3
            // completed; large: 6 + 2; medium: 3), including the widest ru
            // date labels (other-year dates such as "30 дек. 2025 г.") and
            // an overflow footer everywhere except small.
            var goals: [Goal] = [
                goal("Yearly report", offset: -351, createdOffset: -400),
                goal("Tickets", offset: -2, createdOffset: -9),
                goal("Call mom", offset: 0, createdOffset: -3),
                goal("Dentist", offset: 1, createdOffset: -3),
                goal("Keys", offset: 5, createdOffset: -2),
                goal("Gifts", offset: 30, createdOffset: -2),
                goal("Insurance", offset: 9, createdOffset: -1),
                goal("Passport", offset: 60, createdOffset: -1),
            ]
            goals += (1...5).map { goal("Idea " + String($0), offset: nil, createdOffset: -$0) }
            goals += (1...4).map { goal("Finished " + String($0), offset: -$0, done: true, createdOffset: -10, updatedOffset: -$0) }
            return GoalQueries.snapshot(of: goals, limit: 20, now: fixedNow, calendar: calendar, locale: ruLocale)
        case .undatedOnly:
            // No goal has a date: the extra-large left ("with dates") column
            // is empty and everything sits in the right column.
            var goals: [Goal] = (1...5).map { goal("Idea number " + String($0), offset: nil, createdOffset: -$0) }
            goals += (1...2).map { goal("Finished " + String($0), offset: -$0, done: true, createdOffset: -10, updatedOffset: -$0) }
            return GoalQueries.snapshot(of: goals, limit: 20, now: fixedNow, calendar: calendar, locale: ruLocale)
        }
    }

    /// Renders every state x scheme for one size, writes PNGs, and asserts
    /// pixel size (points x 2) and a non-trivial file size.
    @MainActor
    private func checkSize(name: String, width: CGFloat, height: CGFloat, makeView: (GoalSnapshot, Bool) -> AnyView) throws {
        try FileManager.default.createDirectory(at: WidgetViewsTestPaths.snapshotDir, withIntermediateDirectories: true)
        for state in State.allCases {
            let snap = snapshot(for: state)
            for scheme: ColorScheme in [.light, .dark] {
                let schemeName = scheme == .light ? "light" : "dark"
                let content = ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    makeView(snap, false)
                }
                .frame(width: width, height: height)
                .environment(\.colorScheme, scheme)

                let rendered = try XCTUnwrap(renderPNG(content), "render returned nil for \(name)-\(state.rawValue)-\(schemeName)")
                XCTAssertEqual(rendered.pixelsWide, Int(width * 2), "\(name)-\(state.rawValue)-\(schemeName) pixel width")
                XCTAssertEqual(rendered.pixelsHigh, Int(height * 2), "\(name)-\(state.rawValue)-\(schemeName) pixel height")
                XCTAssertGreaterThan(rendered.data.count, 2048, "\(name)-\(state.rawValue)-\(schemeName) file too small: \(rendered.data.count) bytes")

                let fileName = name + "-" + state.rawValue + "-" + schemeName + ".png"
                let url = WidgetViewsTestPaths.snapshotDir.appendingPathComponent(fileName)
                try rendered.data.write(to: url)
            }
        }
        print("SNAPSHOTS_OK \(name) \(width)x\(height) states=\(State.allCases.count)")
    }

    @MainActor
    func testSnapshotsSmall() throws {
        try checkSize(name: "small", width: MacOSSnapshotFrame.smallWidth, height: MacOSSnapshotFrame.smallHeight) { snap, _ in
            AnyView(SmallGoalsView(snapshot: snap))
        }
    }

    @MainActor
    func testSnapshotsMedium() throws {
        try checkSize(name: "medium", width: MacOSSnapshotFrame.mediumWidth, height: MacOSSnapshotFrame.mediumHeight) { snap, interactive in
            AnyView(MediumGoalsView(snapshot: snap, isInteractive: interactive))
        }
    }

    @MainActor
    func testSnapshotsLarge() throws {
        try checkSize(name: "large", width: MacOSSnapshotFrame.largeWidth, height: MacOSSnapshotFrame.largeHeight) { snap, interactive in
            AnyView(LargeGoalsView(snapshot: snap, isInteractive: interactive))
        }
    }

    @MainActor
    func testSnapshotsExtraLarge() throws {
        try checkSize(name: "extraLarge", width: MacOSSnapshotFrame.extraLargeWidth, height: MacOSSnapshotFrame.extraLargeHeight) { snap, interactive in
            AnyView(ExtraLargeGoalsView(snapshot: snap, isInteractive: interactive))
        }
    }

    /// One interactive (Button(intent:)) render per size must produce a
    /// non-nil image at the expected pixel size (in-memory only).
    @MainActor
    func testInteractiveRendersNonNil() throws {
        let snap = snapshot(for: .populated)
        let cases: [(String, CGFloat, CGFloat, AnyView)] = [
            ("small", MacOSSnapshotFrame.smallWidth, MacOSSnapshotFrame.smallHeight, AnyView(SmallGoalsView(snapshot: snap))),
            ("medium", MacOSSnapshotFrame.mediumWidth, MacOSSnapshotFrame.mediumHeight, AnyView(MediumGoalsView(snapshot: snap, isInteractive: true))),
            ("large", MacOSSnapshotFrame.largeWidth, MacOSSnapshotFrame.largeHeight, AnyView(LargeGoalsView(snapshot: snap, isInteractive: true))),
            ("extraLarge", MacOSSnapshotFrame.extraLargeWidth, MacOSSnapshotFrame.extraLargeHeight, AnyView(ExtraLargeGoalsView(snapshot: snap, isInteractive: true))),
        ]
        for (name, width, height, view) in cases {
            let content = ZStack {
                Color(nsColor: .windowBackgroundColor)
                view
            }
            .frame(width: width, height: height)
            .environment(\.colorScheme, .light)
            let rendered = try XCTUnwrap(renderPNG(content), "interactive render nil for " + name)
            XCTAssertEqual(rendered.pixelsWide, Int(width * 2), name)
            XCTAssertEqual(rendered.pixelsHigh, Int(height * 2), name)
            XCTAssertGreaterThan(rendered.data.count, 2048, name)
            print("INTERACTIVE_OK", name, rendered.pixelsWide, "x", rendered.pixelsHigh, rendered.data.count)
        }
    }
}
#endif
