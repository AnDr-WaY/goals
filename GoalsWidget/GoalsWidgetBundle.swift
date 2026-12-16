import SwiftUI
import WidgetKit

/// Widget bundle entry point for the Goals widget extension.
///
/// Registers the single ``GoalsWidget`` widget; the AppIntent used by the
/// widget views lives in the WidgetViews package and needs no registration here.
@main
struct GoalsWidgetBundle: WidgetBundle {
    /// The widgets provided by this extension.
    var body: some Widget {
        GoalsWidget()
    }
}