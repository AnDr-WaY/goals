import Foundation

#if os(macOS)
import Security
#endif

/// Where the shared JSON document lives on disk.
///
/// Invariant: directoryURL is the directory the store file is read from /
/// written to; accessing it creates intermediate directories on a
/// best-effort basis (a failure is ignored there and surfaced later by
/// GoalFileStore.save/mutate as GoalStoreError.writeFailed).
/// An absolute directory string (starting with "/") is honoured as-is;
/// this is how tests point the store at a temporary directory, and how the
/// appGroup fallback can be exercised without touching the real Library.
///
/// App Group availability (important, verified on macOS 27.2): in an
/// unsandboxed, unentitled process, FileManager.containerURL(forSecurity-
/// ApplicationGroupIdentifier:) returns a formula URL for *any* group id,
/// even though the container directory does not exist and creating it fails
/// with EPERM. Treating "non-nil containerURL" as availability would send
/// the unentitled app/widget (the configuration in project.yml: ad-hoc, no
/// sandbox, no entitlements) to an unwritable path. Availability therefore
/// means: on macOS, the process's own entitlements (via SecTask) actually
/// contain the group id — verified with a locally codesigned probe binary,
/// where SecTaskCopyValueForEntitlement("com.apple.security.application-
/// groups") returned the group array entitled and nil unentitled. On other
/// platforms (iOS, where SecTask is unavailable and the sandbox enforces
/// entitlements), a non-nil containerURL is taken as availability.
public enum StoreLocation: Equatable, Sendable {
    /// App Group container subdirectory (used only when the entitlement is actually available to this process).
    case appGroup(groupID: String, directory: String)
    /// ~/Library/Application Support/<directory> (or the absolute path itself).
    case applicationSupport(directory: String)

    /// App Group identifier shared by the app and the widget extension.
    public static let appGroupID: String = "group.com.andrway.goals"
    /// Subdirectory name under the container / Application Support.
    public static let directoryName: String = "Goals"
    /// .appGroup(groupID: appGroupID, directory: directoryName) when that App Group is available to this process (see type doc), else .applicationSupport(directoryName).
    public static let shared: StoreLocation = {
        if availableContainerURL(forGroupID: StoreLocation.appGroupID) != nil {
            return .appGroup(groupID: StoreLocation.appGroupID, directory: StoreLocation.directoryName)
        }
        return .applicationSupport(directory: StoreLocation.directoryName)
    }()

    /// Resolved directory URL. Creates intermediate directories on access (best effort, see type doc).
    ///
    /// appGroup -> available container URL/directory (falls back to
    /// Application Support when the container is unavailable to this
    /// process); applicationSupport -> ~/Library/Application
    /// Support/directory. Absolute directory values are honoured as-is.
    public var directoryURL: URL {
        let url: URL
        switch self {
        case let .appGroup(groupID, directory):
            if let container = Self.availableContainerURL(forGroupID: groupID) {
                url = Self.resolved(base: container, directory: directory)
            } else {
                url = Self.resolved(base: Self.applicationSupportBase(), directory: directory)
            }
        case let .applicationSupport(directory):
            url = Self.resolved(base: Self.applicationSupportBase(), directory: directory)
        }
        Self.ensureDirectory(at: url)
        return url
    }

    /// Container URL for groupID when the group is available to this process, else nil. See type doc for the macOS entitlement check.
    static func availableContainerURL(forGroupID groupID: String) -> URL? {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) else {
            return nil
        }
        #if os(macOS)
        return Self.entitlementsContain(groupID: groupID) ? url : nil
        #else
        return url
        #endif
    }

    #if os(macOS)
    /// True when this process's entitlements list the given App Group.
    ///
    /// Uses the full entitlement key; the short "application-groups" key
    /// returns nil even in an entitled process (verified by probe).
    static func entitlementsContain(groupID: String) -> Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        guard let value = SecTaskCopyValueForEntitlement(
            task,
            "com.apple.security.application-groups" as CFString,
            nil
        ) else { return false }
        guard let groups = value as? [String] else { return false }
        return groups.contains(groupID)
    }
    #endif

    /// Base ~/Library/Application Support directory, with a home-based fallback.
    static func applicationSupportBase() -> URL {
        if let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return url
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
    }

    /// Joins directory onto base, honouring absolute paths and "~/..." expansion.
    static func resolved(base: URL, directory: String) -> URL {
        if directory.hasPrefix("/") {
            return URL(fileURLWithPath: directory, isDirectory: true)
        }
        if directory.hasPrefix("~/") {
            return URL(fileURLWithPath: (directory as NSString).expandingTildeInPath, isDirectory: true)
        }
        if directory.isEmpty {
            return base
        }
        return base.appendingPathComponent(directory, isDirectory: true)
    }

    /// Creates the directory (and intermediates) if possible; failures are ignored here.
    static func ensureDirectory(at url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    }
}