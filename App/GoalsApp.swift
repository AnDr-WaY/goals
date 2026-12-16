import SwiftUI
import AppKit
import GoalsCore

/// «Цели» — single editor window. Closing the window does NOT quit the app:
/// no termination-on-last-window code and no manual reopen handling exist
/// here (or anywhere in App/), so the default SwiftUI behaviour applies —
/// the process stays alive and a Dock click (or deep link) reopens the window
/// via the WindowGroup below.
@main
struct GoalsApp: App {
    @State private var model = EditorModel()
    @Environment(\.openWindow) private var openWindow

    /// The application scene: one editor window, deep links goals://editor and goals://add.
    var body: some Scene {
        WindowGroup("app.title", id: "editor") {
            EditorView(model: model)
                .frame(minWidth: 420, minHeight: 320)
                .onAppear { model.loadIfNeeded() }
                .onOpenURL { url in
                    // goals://add makes EditorModel create + focus a new draft row;
                    // goals://editor only shows the window (activation + open).
                    model.handle(url: url)
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "editor")
                }
        }
        .defaultSize(width: 520, height: 480)
        .commands {
            // ⌘N means "new goal" in this single-window editor (spec 4.4), not
            // "new window": drop the default WindowGroup new-item command so the
            // toolbar button shortcut always creates a goal row instead.
            CommandGroup(replacing: .newItem) { }
        }
    }

    /// Registers process-lifetime notifications once: load the store at launch,
    /// flush pending edits on termination, reload from disk on activation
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
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { sharedModel.reloadFromStore() }
        }
    }
}