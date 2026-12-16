import Foundation
import WidgetKit

/// Forces WidgetKit timelines to reload so widgets pick up fresh snapshots.
///
/// Safe to call from any process (app, widget extension, or a test runner)
/// and from any thread: WidgetCenter.reloadTimelines(ofKind:) is not
/// main-actor-isolated and only hands the request to the system.
public enum WidgetReloader {
    /// Widget kind string; must match the WidgetBundle registration in GoalsWidget.
    public static let kind: String = "GoalsWidget"

    /// WidgetCenter.shared.reloadTimelines(ofKind: kind), issued synchronously
    /// on the calling thread.
    ///
    /// Deliberately not deferred to the main queue: the toggle intent's
    /// perform() runs off the main actor, and an extension may be suspended
    /// as soon as it returns, which could drop a queued reload.
    public static func reloadAll() {
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetReloader.kind)
    }
}
