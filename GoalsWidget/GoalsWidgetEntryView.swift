import GoalsCore
import SwiftUI
import WidgetKit
import WidgetViews

/// Root widget view: picks the family view from the entry's snapshot.
///
/// The package views own their padding and have no background, so this view
/// supplies the widget background for every family. Exactly one widget
/// URL modifier exists in the hierarchy: the small family (which has no
/// per-row toggles) is tappable as a whole via `goals://editor`. Medium,
/// large and extra-large rows handle their own taps (toggle intents and the
/// package header link), so they get no whole-widget URL here. The add deep
/// link is deliberately unused by the widget in v1.
struct GoalsWidgetEntryView: View {
    /// Families whose rows expose interactive toggles.
    ///
    /// Medium, large and extra-large render rows with `isInteractive: true`
    /// (evaluated from this set); small never does. This is the single place
    /// that decides which families are interactive.
    static let interactiveFamilies: Set<WidgetFamily> = [.systemMedium, .systemLarge, .systemExtraLarge]

    /// Timeline entry to render (snapshot pre-computed for `entry.date`).
    let entry: GoalsTimelineEntry

    /// Current widget family provided by WidgetKit.
    @Environment(\.widgetFamily) private var family

    /// Whether rows in the current family are interactive (see `interactiveFamilies`).
    private var isInteractive: Bool {
        Self.interactiveFamilies.contains(family)
    }

    /// Family content on the shared widget background.
    var body: some View {
        content
            .containerBackground(for: .widget) {
                Color("WidgetBackground")
            }
    }

    /// The per-family package view for the current family.
    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemSmall:
            SmallGoalsView(snapshot: entry.snapshot)
                .widgetURL(DeepLink.editor)
        case .systemMedium:
            MediumGoalsView(snapshot: entry.snapshot, isInteractive: isInteractive)
        case .systemLarge:
            LargeGoalsView(snapshot: entry.snapshot, isInteractive: isInteractive)
        case .systemExtraLarge:
            ExtraLargeGoalsView(snapshot: entry.snapshot, isInteractive: isInteractive)
        default:
            MediumGoalsView(snapshot: entry.snapshot, isInteractive: isInteractive)
        }
    }
}