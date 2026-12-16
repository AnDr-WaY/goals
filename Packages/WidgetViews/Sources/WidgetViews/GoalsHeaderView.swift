import GoalsCore
import SwiftUI

/// Widget header: the localized title plus a counter chip, wrapped in a
/// Link to the editor (DeepLink.editor). The whole header is the Link
/// target; row buttons stay siblings of it, never children (spec Section 3).
public struct GoalsHeaderView: View {
    private let snapshot: GoalSnapshot

    /// Creates the header for a snapshot.
    public init(snapshot: GoalSnapshot) {
        self.snapshot = snapshot
    }

    /// The header content as a Link to goals://editor.
    public var body: some View {
        Link(destination: DeepLink.editor) {
            GoalsHeaderContent(snapshot: snapshot)
        }
        .buttonStyle(.plain)
    }
}

/// Header content without the Link (used by the small family, whose whole
/// widget tap is supplied by the extension via .widgetURL).
struct GoalsHeaderContent: View {
    let snapshot: GoalSnapshot

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("widget.header", bundle: .module)
                .font(.headline.weight(.semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .widgetAccentable()
            Spacer(minLength: 8)
            chip
        }
    }

    /// Counter chip: red overdue phrase when anything is overdue, else the
    /// plain active count; no chip when nothing is active (spec Section 2.4).
    /// The chip is always one line at its ideal width: a long phrase (a
    /// four-digit count) shrinks the title instead of wrapping the capsule
    /// onto a second line, which would grow the header and push the rows
    /// down on every reload.
    @ViewBuilder
    private var chip: some View {
        if snapshot.overdueCount > 0 {
            Text(GoalsStrings.overdueCount(snapshot.overdueCount))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.red)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.12), in: Capsule())
        } else if snapshot.activeCount > 0 {
            Text("\(snapshot.activeCount)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.15), in: Capsule())
                .accessibilityLabel(GoalsStrings.activeCount(snapshot.activeCount))
        }
    }
}
