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
/// Invariant: an undecodable file is never silently destroyed. When the most
/// recent load on this instance recorded .corrupt, the next save()/mutate()
/// first copies the file aside as "<file>.corrupt-<local timestamp>"
/// (best effort), so the bytes stay recoverable by hand.
///
/// Encoding: JSONEncoder/Decoder with ISO-8601 dates, sorted keys, pretty
/// printed. Dates are written with millisecond precision
/// (2026-12-16T09:00:00.123Z): GoalQueries orders goals by createdAt /
/// updatedAt, so whole-second storage would reorder same-second goals after
/// a reload. The decoder accepts both spellings explicitly (it does not
/// rely on the OS parser being lenient about fractional seconds), so files
/// written by earlier builds still load.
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
    /// Set by loadLocked() when the file on disk was undecodable; consumed by
    /// the next quarantineCorruptFileLocked(). Guarded by `lock`.
    private var needsQuarantine = false

    /// Timestamp for quarantine copy names: local time, digits and dashes
    /// only (locale-independent). Used under `lock` only.
    private static let quarantineStamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    /// ISO-8601 writer with millisecond precision (see the type doc).
    private static let fractionalISO8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let string = GoalFileStore.fractionalISO8601.string(from: date)
            guard !string.isEmpty else {
                throw EncodingError.invalidValue(
                    date,
                    EncodingError.Context(
                        codingPath: encoder.codingPath,
                        debugDescription: "date could not be formatted as ISO-8601"
                    )
                )
            }
            var container = encoder.singleValueContainer()
            try container.encode(string)
        }
        return encoder
    }()

    /// ISO-8601 reader pair for the decoder: one formatter per spelling.
    private static let fractionalReader: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainReader: ISO8601DateFormatter = ISO8601DateFormatter()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = GoalFileStore.fractionalReader.date(from: string)
                ?? GoalFileStore.plainReader.date(from: string) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected date string to be ISO8601-formatted."
                )
            }
            return date
        }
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
    /// Does not change lastLoadFailure. When the most recent load on this
    /// instance found the file undecodable, the file is first copied aside
    /// (see the type doc): a blind save must not destroy recoverable bytes.
    public func save(_ list: GoalList) throws {
        lock.lock()
        defer { lock.unlock() }
        try withExclusiveFileLock {
            quarantineCorruptFileLocked()
            try saveLocked(list)
        }
    }

    /// Under the locks: load -> body -> save. Throws GoalStoreError.writeFailed on I/O or encoding failure.
    ///
    /// Errors thrown by body propagate unchanged and leave the file untouched
    /// (save is never reached). The load step records lastLoadFailure exactly
    /// as load() does. When that load found the file undecodable, the file is
    /// copied aside before it is replaced (see the type doc).
    public func mutate<T>(_ body: (inout GoalList) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        return try withExclusiveFileLock {
            var list = loadLocked()
            let result = try body(&list)
            quarantineCorruptFileLocked()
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
            needsQuarantine = false
            return .empty
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try decoder.decode(GoalList.self, from: data)
            _lastLoadFailure = nil
            needsQuarantine = false
            return decoded
        } catch {
            _lastLoadFailure = .corrupt(String(describing: error))
            needsQuarantine = true
            return .empty
        }
    }

    /// Copies an undecodable store file aside before this instance replaces
    /// it: "<file>.corrupt-<local timestamp>", with a "-N" suffix when that
    /// name is taken. Acts only after a load on this instance recorded
    /// .corrupt (the flag is then cleared, so one corruption yields one
    /// copy). Best effort and never throws: a failed copy must not block the
    /// write, and the copy is a convenience for manual recovery, not a
    /// guarantee. Callers must hold `lock`.
    private func quarantineCorruptFileLocked() {
        guard needsQuarantine else { return }
        needsQuarantine = false
        let manager = FileManager.default
        let sourcePath = fileURL.path
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: sourcePath, isDirectory: &isDirectory), !isDirectory.boolValue else { return }
        let base = sourcePath + ".corrupt-" + Self.quarantineStamp.string(from: Date())
        var candidate = base
        var suffix = 1
        while manager.fileExists(atPath: candidate), suffix < 100 {
            candidate = base + "-" + String(suffix)
            suffix += 1
        }
        guard !manager.fileExists(atPath: candidate) else { return }
        try? manager.copyItem(atPath: sourcePath, toPath: candidate)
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
        // Rename is atomic for readers only; flush the data first so a crash
        // right after the rename can never surface an empty or partial file.
        Self.flushToDisk(tempURL)
        if Darwin.rename(tempURL.path, fileURL.path) != 0 {
            let code = errno
            try? manager.removeItem(at: tempURL)
            let message = String(cString: strerror(code))
            throw GoalStoreError.writeFailed("rename to \(fileURL.path) failed (errno \(code)): \(message)")
        }
        Self.flushToDisk(directory)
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

    /// Best-effort durability step of the atomic write: fsync of a path (the
    /// temp file before the rename, the directory after it). Failures are
    /// ignored on purpose — a volume that rejects fsync still gets the plain
    /// write + rename instead of a failed save.
    private static func flushToDisk(_ url: URL) {
        #if canImport(Darwin)
        let fd = Darwin.open(url.path, O_RDONLY)
        guard fd >= 0 else { return }
        _ = Darwin.fsync(fd)
        Darwin.close(fd)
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