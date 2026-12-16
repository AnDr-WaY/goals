import GoalsCore
import SwiftUI
import WidgetKit

/// One widget row: toggle circle (18 pt visual, 28 pt slot), one-line
/// goal text, and a trailing due-date label that is never truncated
/// (UX spec Section 2.3). Done rows use secondary text, no strikethrough.
struct GoalRowView: View {
    let item: GoalViewItem
    let isInteractive: Bool
    /// Small only: hide the date entirely when text + date cannot fit
    /// (spec Section 2.7); larger sizes truncate the text instead.
    let hideDateIfNeeded: Bool
    /// Toggle slot size: 28 pt interactive hit area, 20 pt in the small
    /// family where the circle is static and has no hit-area requirement.
    let slotSize: CGFloat

    @Environment(\.widgetRenderingMode) private var renderingMode

    init(item: GoalViewItem, isInteractive: Bool = true, hideDateIfNeeded: Bool = false, slotSize: CGFloat = 28) {
        self.item = item
        self.isInteractive = isInteractive
        self.hideDateIfNeeded = hideDateIfNeeded
        self.slotSize = slotSize
    }

    private var isOverdue: Bool {
        if case .overdue = item.status { return true }
        return false
    }

    private var dateColor: Color {
        if item.isDone { return .secondary }
        if isOverdue { return .red }
        if item.status == .today { return .primary }
        return .secondary
    }

    private var dateWeight: Font.Weight {
        if item.isDone { return .regular }
        if isOverdue { return .medium }
        if item.status == .today { return .regular }
        return .regular
    }

    /// VoiceOver label for the text + date group: text, then date or the
    /// localized "no date" phrase (spec Sections 5.2 and 6).
    private var rowAccessibilityLabel: String {
        let tail = item.dateLabel ?? GoalsStrings.text("date.none")
        return "\(item.text), \(tail)"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            toggleSlot
            textAndDate
        }
    }

    /// The 18 pt circle in a 28 pt slot; a Button(intent:) when interactive,
    /// a static image otherwise (spec Sections 2.3 and 6).
    @ViewBuilder
    private var toggleSlot: some View {
        let circle = ZStack {
            if item.isDone && renderingMode == .fullColor {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 18, height: 18)
                    .widgetAccentable()
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.white)
                    .widgetAccentable()
            } else if item.isDone {
                // Tinted rendering: a filled accent circle + accent checkmark
                // merge into a dot, so draw ring + checkmark instead.
                Circle()
                    .stroke(Color.accentColor, lineWidth: 1.5)
                    .frame(width: 18, height: 18)
                    .widgetAccentable()
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                    .widgetAccentable()
            } else {
                Circle()
                    .stroke(Color.secondary, lineWidth: 1.5)
                    .frame(width: 18, height: 18)
            }
        }
        .frame(width: slotSize, height: slotSize)

        if isInteractive {
            Button(intent: ToggleGoalDoneIntent(goalID: item.id)) {
                circle
            }
            .buttonStyle(.plain)
            .accessibilityLabel(GoalsStrings.text(item.isDone ? "row.undone.toggle" : "row.done.toggle"))
        } else {
            circle.accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var textAndDate: some View {
        if hideDateIfNeeded && item.dateLabel != nil {
            ViewThatFits(in: .horizontal) {
                labeledRow(includeDate: true)
                labeledRow(includeDate: false)
            }
        } else {
            labeledRow(includeDate: true)
        }
    }

    /// Text + trailing date. The stack spacing is 0 so that the Spacer
    /// carries the whole minimum gap (spec Section 2.3: at least 4 pt between
    /// the goal text and its date). With a stack spacing on both sides of the
    /// Spacer the gap was 20 pt, which made ViewThatFits drop dates in the
    /// narrow small-family column.
    private func labeledRow(includeDate: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(item.text)
                .font(.subheadline)
                .foregroundStyle(item.isDone ? Color.secondary : Color.primary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if includeDate, let label = item.dateLabel {
                Text(label)
                    .font(.caption.weight(dateWeight))
                    .foregroundStyle(dateColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowAccessibilityLabel)
    }
}
