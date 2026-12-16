import Foundation
import WidgetKit

/// Forces WidgetKit timelines to reload so widgets pick up fresh snapshots.
///
/// Safe to call from any process (app, widget extension, or a test runner):
/// when already on the main queue the reload is issued directly, otherwise
/// it is dispatched asynchronously to the main queue (non-blocking).
public enum WidgetReloader {
    /// Widget kind string; must match the WidgetBundle registration in GoalsWidget.
    public static let kind: String = "GoalsWidget"

    /// WidgetCenter.shared.reloadTimelines(ofKind: kind). Safe to call from any process (test runner included).
    public static func reloadAll() {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetReloader.kind)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    WidgetCenter.shared.reloadTimelines(ofKind: WidgetReloader.kind)
                }
            }
        }
    }
}