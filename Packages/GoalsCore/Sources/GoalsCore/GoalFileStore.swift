import Foundation

#if canImport(Darwin)
import Darwin
#endif

/// Thread-safe JSON store shared by the app process and the widget-extension process.
///
/// Invariant: writes are atomic (temp file + rename) and serialized across
/// threads (in-process lock) and across processes (an exclusive advisory lock
/// on "<file>.lock").
/// Invariant: load() never throws — missing/corrupt/undecodable file yields
/// GoalList.empty and records lastLoadFailure.
///
/// Encoding: JSONEncoder/Decoder with ISO-8601 dates, sorted keys, pretty
/// printed. Note ISO-8601 dates carry whole-second precision, so a stored
/// Date with sub-second components loads back truncated to the second.
///
/// Cross-process locking note: Swift imports the C flock() function name as
/// the flock struct type, so flock(fd, LOCK_EX) is not callable directly.
/// The equivalent exclusive blocking advisory lock is taken with
/// fcntl(fd, F_SETLKW, F_WRLCK) on a file opened O_CREAT|O_RDWR — same
/// cross-process exclusion guarantee for the app/widget pair. In-process
/// serialization is provided by the lock below, which is also what makes
/// the (per-process) fcntl lock safe between threads of one process.
public final class GoalFileStore: GoalStoring, @unchecked Sendable {

    /// Location of the JSON file (directory resolved at init; directories are created best-effort by StoreLocation.directoryURL).
    public let fileURL: URL

    private let location: StoreLocation
    private let fileName: String
    private let lock = NSRecursiveLock()
    private var _lastLoadFailure: GoalLoadFailure?

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// Creates a store. fileName is appended to location.directoryURL unless it is an absolute path.
    public init(location: StoreLocation = .shared, fileName: String = "goals.json") {
        self.location = location
        self.fileName = fileName
        if fileName.hasPrefix("/") {
            self.fileURL = URL(fileURLWithPath: fileName, isDirectory: false)
        } else {
            self.fileURL = location.directoryURL.appendingPathComponent(fileName)
        }
    }

    /// Failure recorded by the most recent load()/mutate() on this instance; nil after a successful load.
    ///
    /// save() alone does not change this value.
    public var lastLoadFailure: GoalLoadFailure? {
        lock.lock()
        defer { lock.unlock() }
        return _lastLoadFailure
    }

    /// Loads the stored list, or GoalList.empty (recording lastLoadFailure) when missing/corrupt. Never throws.
    public func load() -> GoalList {
        lock.lock()
        defer { lock.unlock() }
        return loadLocked()
    }

    /// Persists the list atomically under the in-process and cross-process locks.
    ///
    /// Throws GoalStoreError.writeFailed on directory creation, encoding, or write/rename failure.
    /// Does not change lastLoadFailure.
    public func save(_ list: GoalList) throws {
        lock.lock()
        defer { lock.unlock() }
        try withExclusiveFileLock {
            try saveLocked(list)
        }
    }

    /// Under the locks: load -> body -> save. Throws GoalStoreError.writeFailed on I/O or encoding failure.
    ///
    /// Errors thrown by body propagate unchanged and leave the file untouched
    /// (save is never reached). The load step records lastLoadFailure exactly
    /// as load() does.
    public func mutate<T>(_ body: (inout GoalList) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return try withExclusiveFileLock {
            var list = loadLocked()
            let result = try body(&list)
            try saveLocked(list)
            return result
        }
    }

    // MARK: - Locked internals (callers must hold `lock`)

    /// Load assuming the in-process lock is held. Atomic rename on the writer
    /// side means a reader sees either the old or the new complete file, so
    /// no cross-process lock is needed here.
    private func loadLocked() -> GoalList {
        _ = location.directoryURL
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else {
            _lastLoadFailure = .missing
            return .empty
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try decoder.decode(GoalList.self, from: data)
            _lastLoadFailure = nil
            return decoded
        } catch {
            _lastLoadFailure = .corrupt(String(describing: error))
            return .empty
        }
    }

    /// Encode + atomic temp-file-then-rename write. Assumes in-process lock is held.
    private func saveLocked(_ list: GoalList) throws {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: location.directoryURL, withIntermediateDirectories: true, attributes: nil)
        } catch {
            throw GoalStoreError.writeFailed(String(describing: error))
        }
        let data: Data
        do {
            data = try encoder.encode(list)
        } catch {
            throw GoalStoreError.writeFailed(String(describing: error))
        }
        let directory = fileURL.deletingLastPathComponent()
        let tempURL = directory.appendingPathComponent(".\(fileName).tmp.\(UUID().uuidString)")
        do {
            try data.write(to: tempURL, options: [])
        } catch {
            try? manager.removeItem(at: tempURL)
            throw GoalStoreError.writeFailed(String(describing: error))
        }
        #if canImport(Darwin)
        if Darwin.rename(tempURL.path, fileURL.path) != 0 {
            let code = errno
            try? manager.removeItem(at: tempURL)
            let message = String(cString: strerror(code))
            throw GoalStoreError.writeFailed("rename to \(fileURL.path) failed (errno \(code)): \(message)")
        }
        #else
        do {
            if manager.fileExists(atPath: fileURL.path) {
                _ = try manager.replaceItem(at: fileURL, withItemAt: tempURL, backupItemName: nil, options: [])
            } else {
                try manager.moveItem(at: tempURL, to: fileURL)
            }
        } catch {
            try? manager.removeItem(at: tempURL)
            throw GoalStoreError.writeFailed(String(describing: error))
        }
        #endif
    }

    /// Runs body under an exclusive advisory lock on "<file>.lock" (O_CREAT|O_RDWR).
    private func withExclusiveFileLock<T>(_ body: () throws -> T) throws -> T {
        #if canImport(Darwin)
        do {
            try FileManager.default.createDirectory(at: location.directoryURL, withIntermediateDirectories: true, attributes: nil)
        } catch {
            throw GoalStoreError.writeFailed(String(describing: error))
        }
        let lockURL = URL(fileURLWithPath: fileURL.path + ".lock")
        let fd = Darwin.open(lockURL.path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else {
            let code = errno
            let message = String(cString: strerror(code))
            throw GoalStoreError.writeFailed("could not open lock file \(lockURL.path) (errno \(code)): \(message)")
        }
        var lockInfo = Darwin.flock()
        lockInfo.l_type = Int16(F_WRLCK)
        lockInfo.l_whence = Int16(SEEK_SET)
        lockInfo.l_start = 0
        lockInfo.l_len = 0
        lockInfo.l_pid = 0
        var result = Darwin.fcntl(fd, F_SETLKW, &lockInfo)
        while result != 0 && errno == EINTR {
            result = Darwin.fcntl(fd, F_SETLKW, &lockInfo)
        }
        guard result == 0 else {
            let code = errno
            let message = String(cString: strerror(code))
            Darwin.close(fd)
            throw GoalStoreError.writeFailed("could not lock \(lockURL.path) (errno \(code)): \(message)")
        }
        defer {
            var unlockInfo = Darwin.flock()
            unlockInfo.l_type = Int16(F_UNLCK)
            unlockInfo.l_whence = Int16(SEEK_SET)
            unlockInfo.l_start = 0
            unlockInfo.l_len = 0
            unlockInfo.l_pid = 0
            _ = Darwin.fcntl(fd, F_SETLK, &unlockInfo)
            Darwin.close(fd)
        }
        return try body()
        #else
        // Non-Darwin fallback (not used on the macOS/iOS deployment targets):
        // rely on the in-process lock held by the caller.
        return try body()
        #endif
    }
}