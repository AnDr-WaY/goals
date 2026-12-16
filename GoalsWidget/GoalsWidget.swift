import GoalsCore
import SwiftUI
import WidgetKit

/// The Goals widget: a static-configuration widget in all four macOS sizes.
///
/// System content margins are disabled because the WidgetViews views own
/// their padding (12 pt, 10 pt for small); the background is supplied by
/// ``GoalsWidgetEntryView`` via `containerBackground`.
struct GoalsWidget: Widget {
    /// The widget configuration.
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetReloader.kind, provider: GoalsTimelineProvider()) { GoalsWidgetEntryView(entry: $0) }
            .configurationDisplayName(LocalizedStringResource("widget.displayName", bundle: .main))
            .description(LocalizedStringResource("widget.description", bundle: .main))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
            .contentMarginsDisabled()
    }
}