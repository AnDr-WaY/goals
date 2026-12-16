import Foundation

/// Persistence boundary for the shared goal list.
///
/// Implementations must be safe to call concurrently; GoalFileStore is the
/// production implementation shared by the app and widget processes.
public protocol GoalStoring: Sendable {
    /// Failure recorded by the most recent load on this instance, if the
    /// implementation records one; nil after a successful load. Default
    /// for stores that do not record it: nil (see extension below).
    var lastLoadFailure: GoalLoadFailure? { get }
    /// Loads the current list. GoalFileStore.load never throws (see GoalFileStore).
    func load() -> GoalList
    /// Persists the list. Throws GoalStoreError.writeFailed on I/O or encoding failure for GoalFileStore.
    func save(_ list: GoalList) throws
    /// Loads the current list, applies body to it, and persists the result as one operation.
    ///
    /// The default implementation is load -> body -> save through load()/save().
    /// GoalFileStore overrides it to hold its in-process and cross-process locks
    /// across the whole read-modify-write, so concurrent app/widget writers
    /// cannot interleave. Errors thrown by body propagate unchanged; on the
    /// default implementation (and in GoalFileStore) nothing is saved then.
    func mutate<T>(_ body: (inout GoalList) throws -> T) throws -> T
}

extension GoalStoring {
    /// Default lastLoadFailure: stores that do not record load failures report nil.
    public var lastLoadFailure: GoalLoadFailure? { nil }

    /// Default mutate: load -> body -> save (see the protocol requirement).
    public func mutate<T>(_ body: (inout GoalList) throws -> T) throws -> T {
        var list = load()
        let result = try body(&list)
        try save(list)
        return result
    }
}

/// Failure to persist the goal list.
public enum GoalStoreError: Error, Equatable {
    /// Underlying error description.
    case writeFailed(String)
}

/// Why the most recent load did not return stored contents, if recorded.
public enum GoalLoadFailure: Equatable, Sendable {
    /// No file existed at load time.
    case missing
    /// The file existed but could not be read/decoded; payload is the error description.
    case corrupt(String)
}