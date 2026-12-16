import SwiftUI
import AppKit
import GoalsCore

/// Keeps the process alive when the editor window is closed (spec 4.1): the single
/// `Window` scene below would otherwise terminate the app after its last window
/// closes. SwiftUI consults the delegate first; false keeps the app running so a
/// Dock click (reopen) or a deep link brings the same window back.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

/// «Цели» — one editor window for the whole app.
///
/// The scene is a `Window`, not a `WindowGroup`: with a WindowGroup every deep link
/// presented extra editor windows (SwiftUI opens one for the external event and
/// openWindow(id:) opened another; measured with a scratch probe on this machine,
/// see README). With a Window scene, openWindow(id:) re-presents the single window:
/// a no-op while it is open, a reopen after it was closed or on a cold launch by URL.
@main
struct GoalsApp: App {
    @State private var model = EditorModel()
    @Environment(\.openWindow) private var openWindow
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// The application scene: one editor window, deep links goals://editor and goals://add.
    var body: some Scene {
        Window("app.title", id: "editor") {
            EditorView(model: model)
                .frame(minWidth: 420, minHeight: 320)
                .onAppear { model.loadIfNeeded() }
                .onOpenURL { url in
                    // goals://add makes EditorModel create + focus a draft row;
                    // goals://editor only shows the window (activation + open).
                    model.handle(url: url)
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "editor")
                }
        }
        .defaultSize(width: 520, height: 480)
        .commands {
            // ⌘N means "new goal" in this single-window editor (spec 4.4), not a
            // window command: keep the menu free so the toolbar button's shortcut
            // always creates a goal row instead.
            CommandGroup(replacing: .newItem) { }
        }
    }

    /// Registers process-lifetime notifications once: load the store at launch,
    /// flush pending edits on termination, reload from disk on activation,
    /// and one trailing widget reload on resign-active after a recent save
    /// (widget toggles become visible; the model itself guards pending edits/focus).
    init() {
        model.loadIfNeeded()
        let sharedModel = model
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { sharedModel.commitNow() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { sharedModel.handleResignActive() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { sharedModel.reloadFromStore() }
        }
    }
}
