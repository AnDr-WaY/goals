import AppIntents
import Foundation
import GoalsCore
import os

/// Toggles one goal's done flag from a widget row (spec Section 3).
///
/// The goal is identified by its UUID string: UUID itself is not a
/// supported AppIntent parameter type, so the parameter is a String and
/// init(goalID:) stores uuidString. perform() flips the flag in the
/// shared store (via GoalStoring.mutate; the file store's locked
/// override keeps the cross-process lock), logs, and reloads the
/// widget timelines.
public struct ToggleGoalDoneIntent: AppIntent {

    /// Intent title shown by the system (intent.toggle.title in the catalog).
    public static var title: LocalizedStringResource {
        LocalizedStringResource("intent.toggle.title", bundle: .module)
    }

    /// Widget-only intent: keep it out of Shortcuts discovery.
    public static var isDiscoverable: Bool { false }

    /// Goal identifier as a UUID string (see the type note above).
    @Parameter(title: LocalizedStringResource("intent.toggle.goal_id", bundle: .module))
    public var goalIDString: String

    /// Creates an empty intent for the system to fill parameters into.
    public init() {
        goalIDString = ""
    }

    /// Creates an intent toggling the goal with the given identity.
    public init(goalID: UUID) {
        goalIDString = goalID.uuidString
    }

    /// Store factory; tests replace it with a temp-dir store and restore it.
    public static var storeProvider: @Sendable () -> any GoalStoring = { GoalFileStore() }

    /// Flips the goal in the store, then reloads widget timelines.
    public func perform() async throws -> some IntentResult {
        let logger = Logger(subsystem: "com.andrway.goals.widget", category: "intent")
        guard let id = UUID(uuidString: goalIDString) else {
            logger.error("ToggleGoalDoneIntent: invalid goal id string")
            return .result()
        }
        do {
            try Self.storeProvider().mutate { $0.toggleDone(id: id) }
        } catch {
            logger.error("ToggleGoalDoneIntent: store update failed")
            throw error
        }
        WidgetReloader.reloadAll()
        logger.info("ToggleGoalDoneIntent: toggled goal")
        return .result()
    }
}
