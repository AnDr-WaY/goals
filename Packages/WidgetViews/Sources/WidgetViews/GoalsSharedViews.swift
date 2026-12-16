import GoalsCore
import SwiftUI

/// Pure layout math shared by the size views (unit-tested directly).
enum GoalsLayout {

    /// Hidden active goals behind a "+ N more" footer.
    static func moreCount(activeCount: Int, rowsShown: Int) -> Int {
        max(0, activeCount - rowsShown)
    }

    /// Large: up to 2 completed rows behind the hairline, shown whenever any
    /// completed goals exist (UX spec addendum 2026-12-16; supersedes the
    /// Section 2.9 "only while fewer than 5 are active" rule, which left
    /// dead space at exactly 5 upcoming rows).
    static func largeCompletedRows(_ snapshot: GoalSnapshot) -> [GoalViewItem] {
        Array(snapshot.completed.prefix(2))
    }

    /// Extra-large columns: dated upcoming (status != .undated, max 8) and
    /// undated upcoming (max 4), preserving snapshot order (Section 2.10).
    static func extraLargeSplit(_ snapshot: GoalSnapshot) -> (dated: [GoalViewItem], undated: [GoalViewItem]) {
        let dated = Array(snapshot.upcoming.filter { item in
            if case .undated = item.status { return false }
            return true
        }.prefix(8))
        let undated = Array(snapshot.upcoming.filter { item in
            if case .undated = item.status { return true }
            return false
        }.prefix(4))
        return (dated: dated, undated: undated)
    }
}

/// The "+ N more" footer (caption, secondary), shown when active goals
/// remain after the visible rows.
struct GoalsFooterView: View {
    let moreCount: Int

    var body: some View {
        Text(GoalsStrings.more(moreCount))
            .font(.caption)
            .foregroundStyle(Color.secondary)
    }
}

/// 0.5 pt hairline used between sections (secondary at 35% opacity).
struct HairlineView: View {
    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.35))
            .frame(height: 0.5)
    }
}

/// Centred empty / all-done states (spec Section 2.6). The isEmpty case
/// wins over all-done; both replace the header and rows entirely.
struct GoalsCenteredStateView: View {
    let snapshot: GoalSnapshot

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                content
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var content: some View {
        if snapshot.isEmpty {
            VStack(spacing: 6) {
                Text("widget.empty.title", bundle: .module)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                Text("widget.empty.hint", bundle: .module)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        } else {
            VStack(spacing: 6) {
                Text("widget.all_done", bundle: .module)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                Text(GoalsStrings.allDoneCount(snapshot.completedCount))
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        }
    }
}

/// True when a centred state (empty or all-done) replaces the size layout.
func goalsShowsCenteredState(_ snapshot: GoalSnapshot) -> Bool {
    snapshot.isEmpty || (snapshot.activeCount == 0 && snapshot.completedCount > 0)
}
