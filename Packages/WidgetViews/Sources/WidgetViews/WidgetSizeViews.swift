import GoalsCore
import SwiftUI

/// systemSmall content: header (no Link; the extension supplies the
/// whole-widget tap via .widgetURL) plus up to 3 upcoming rows with static
/// circles and no footer (spec Section 2.7).
public struct SmallGoalsView: View {
    private let snapshot: GoalSnapshot

    /// Creates the small view for a snapshot.
    public init(snapshot: GoalSnapshot) {
        self.snapshot = snapshot
    }

    /// Small layout; empty / all-done render as centred states.
    public var body: some View {
        Group {
            if goalsShowsCenteredState(snapshot) {
                GoalsCenteredStateView(snapshot: snapshot)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    GoalsHeaderContent(snapshot: snapshot)
                        .padding(.bottom, 2)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(snapshot.upcoming.prefix(3))) { item in
                            GoalRowView(item: item, isInteractive: false, hideDateIfNeeded: true)
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// systemMedium content: header Link, up to 3 upcoming rows with toggles,
/// and a "+ N more" footer on overflow (spec Section 2.8).
public struct MediumGoalsView: View {
    private let snapshot: GoalSnapshot
    private let isInteractive: Bool

    /// Creates the medium view for a snapshot; pass isInteractive: false
    /// to render static circles (previews and snapshot tests).
    public init(snapshot: GoalSnapshot, isInteractive: Bool = true) {
        self.snapshot = snapshot
        self.isInteractive = isInteractive
    }

    /// Medium layout; empty / all-done render as centred states.
    public var body: some View {
        Group {
            if goalsShowsCenteredState(snapshot) {
                GoalsCenteredStateView(snapshot: snapshot)
            } else {
                content
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var content: some View {
        let rows = Array(snapshot.upcoming.prefix(3))
        let more = GoalsLayout.moreCount(activeCount: snapshot.activeCount, rowsShown: rows.count)
        return VStack(alignment: .leading, spacing: 6) {
            GoalsHeaderView(snapshot: snapshot)
                .padding(.bottom, 2)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows) { item in
                    GoalRowView(item: item, isInteractive: isInteractive)
                }
            }
            if more > 0 {
                GoalsFooterView(moreCount: more)
            }
        }
    }
}

/// systemLarge content: header Link, up to 6 upcoming rows with toggles,
/// then (whenever any completed goals exist) a hairline and up to 2 muted
/// completed rows, plus a "+ N more" footer on overflow (Section 2.9 as
/// amended by the 2026-12-16 addendum in the UX spec).
public struct LargeGoalsView: View {
    private let snapshot: GoalSnapshot
    private let isInteractive: Bool

    /// Creates the large view for a snapshot; pass isInteractive: false
    /// to render static circles (previews and snapshot tests).
    public init(snapshot: GoalSnapshot, isInteractive: Bool = true) {
        self.snapshot = snapshot
        self.isInteractive = isInteractive
    }

    /// Large layout; empty / all-done render as centred states.
    public var body: some View {
        Group {
            if goalsShowsCenteredState(snapshot) {
                GoalsCenteredStateView(snapshot: snapshot)
            } else {
                content
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var content: some View {
        let rows = Array(snapshot.upcoming.prefix(6))
        let completed = GoalsLayout.largeCompletedRows(snapshot)
        let more = GoalsLayout.moreCount(activeCount: snapshot.activeCount, rowsShown: rows.count)
        return VStack(alignment: .leading, spacing: 6) {
            GoalsHeaderView(snapshot: snapshot)
                .padding(.bottom, 2)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows) { item in
                    GoalRowView(item: item, isInteractive: isInteractive)
                }
            }
            if !completed.isEmpty {
                HairlineView()
                    .padding(.vertical, 2)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(completed) { item in
                        GoalRowView(item: item, isInteractive: isInteractive)
                    }
                }
            }
            if more > 0 {
                GoalsFooterView(moreCount: more)
            }
        }
    }
}

/// systemExtraLarge content: header Link over two columns - dated upcoming
/// (left, about 62%, max 8 rows) and undated upcoming then completed
/// (right, about 38%, max 4 + 3 rows) - split by a vertical hairline
/// (spec Section 2.10). The right column keeps its width when empty.
public struct ExtraLargeGoalsView: View {
    private let snapshot: GoalSnapshot
    private let isInteractive: Bool

    /// Creates the extra-large view for a snapshot; pass isInteractive:
    /// false to render static circles (previews and snapshot tests).
    public init(snapshot: GoalSnapshot, isInteractive: Bool = true) {
        self.snapshot = snapshot
        self.isInteractive = isInteractive
    }

    /// Extra-large layout; empty / all-done render as centred states.
    public var body: some View {
        Group {
            if goalsShowsCenteredState(snapshot) {
                GoalsCenteredStateView(snapshot: snapshot)
            } else {
                content
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var content: some View {
        let split = GoalsLayout.extraLargeSplit(snapshot)
        let completed = Array(snapshot.completed.prefix(3))
        let shown = split.dated.count + split.undated.count
        let more = GoalsLayout.moreCount(activeCount: snapshot.activeCount, rowsShown: shown)
        return VStack(alignment: .leading, spacing: 6) {
            GoalsHeaderView(snapshot: snapshot)
                .padding(.bottom, 2)
            GeometryReader { geometry in
                let spacing: CGFloat = 12
                let available = max(0, geometry.size.width - spacing * 2 - 0.5)
                HStack(alignment: .top, spacing: spacing) {
                    leftColumn(dated: split.dated)
                        .frame(width: available * 0.62, alignment: .topLeading)
                    Rectangle()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 0.5)
                        .frame(maxHeight: .infinity)
                    rightColumn(undated: split.undated, completed: completed)
                        .frame(width: available * 0.38, alignment: .topLeading)
                }
                .frame(maxHeight: .infinity, alignment: .topLeading)
            }
            if more > 0 {
                GoalsFooterView(moreCount: more)
            }
        }
    }

    private func leftColumn(dated: [GoalViewItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !dated.isEmpty {
                columnCaption("col.dated")
                ForEach(dated) { item in
                    GoalRowView(item: item, isInteractive: isInteractive)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func rightColumn(undated: [GoalViewItem], completed: [GoalViewItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !undated.isEmpty {
                columnCaption("col.undated")
                ForEach(undated) { item in
                    GoalRowView(item: item, isInteractive: isInteractive)
                }
            }
            if !completed.isEmpty {
                if !undated.isEmpty {
                    HairlineView()
                        .padding(.vertical, 2)
                }
                columnCaption("col.completed")
                ForEach(completed) { item in
                    GoalRowView(item: item, isInteractive: isInteractive)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func columnCaption(_ key: String) -> some View {
        Text(LocalizedStringKey(key), bundle: .module)
            .font(.caption)
            .foregroundStyle(Color.secondary)
    }
}
