import Darwin
import Foundation
import Synchronization

public struct AppendResult: Equatable, Sendable {
    /// The journal was rotated just before these records were written.
    public var rotated: Bool
    /// Something else wrote to, rotated or replaced the journal since this instance's previous append.
    public var foreignWrite: Bool
}

/// Messages are fixed text. They never include journal content.
public enum JournalError: Error, Equatable, CustomStringConvertible {
    case unsafePath(String)
    case sharedFolder
    case oldFolder
    case oldFormat
    case lockTimeout
    case system(operation: String, code: Int32)

    public var description: String {
        switch self {
        case let .unsafePath(name): "refusing to use \(name): it is a symbolic link, has the wrong type, or has another owner"
        case .sharedFolder: "refusing to use the \(Journal.sharedFolderName) log folder itself, because other tools share it. Use a folder inside it"
        case .oldFolder: "refusing to use the log folder of the old recorder. Use another folder"
        case .oldFormat: "refusing to write to the journal folder: it holds a recording in the old format, which could be lost. Use another folder"
        case .lockTimeout: "timed out waiting for the journal lock"
        case let .system(operation, code): "journal \(operation) failed: \(String(cString: strerror(code)))"
        }
    }
}

public final class Journal: Sendable {
    static let currentName = "journal.jsonl"
    static let previousName = "journal.1.jsonl"
    static let lockName = "journal.lock"
    /// In `~/Library/Logs`. Other OmniSpaceWM tools use it too, so it is never removed and its permissions are never changed.
    static let sharedFolderName = "omnispacewm"

    private struct Position: Equatable {
        var device: dev_t
        var inode: ino_t
        var size: off_t
    }

    private let directory: URL
    private let maxBytes: Int
    /// File position after this instance's last append. The mutex also serializes threads sharing one instance.
    private let last = Mutex<Position?>(nil)

    public init(directory: URL, maxBytes: Int = 4 * 1024 * 1024) throws {
        self.directory = directory
        self.maxBytes = maxBytes
        try Self.refuseOldFormat(in: directory)
        _ = try Self.openDirectory(directory, create: true)
    }

    /// `OSREC_LOG_DIR`, or `~/Library/Logs/omnispacewm/osrec`.
    public static func defaultDirectory() -> URL {
        if let path = ProcessInfo.processInfo.environment["OSREC_LOG_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/\(sharedFolderName)/osrec", isDirectory: true)
    }

    public func append(_ records: [Record]) throws -> AppendResult {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let lines = try records.map { try encoder.encode($0) + [0x0A] }
        let total = lines.reduce(0) { $0 + $1.count }

        return try last.withLock { last in
            let dir = try Self.openDirectory(directory, create: true)
            let lock = try Self.openFile(Self.lockName, in: dir, flags: O_RDWR | O_CREAT)
            try Self.lock(lock, LOCK_EX)
            defer { flock(lock.raw, LOCK_UN) }

            var file = try Self.openFile(Self.currentName, in: dir, flags: O_RDWR | O_CREAT | O_APPEND)
            var position = try Self.position(file)
            let foreignWrite = last.map { $0 != position } ?? false
            // The old recorder may have written since this instance was created or last wrote.
            if last != position { try Self.refuseOldFormat(in: directory) }

            if position.size > 0, !records.isEmpty, Int(position.size) + total > maxBytes {
                // This replaces the previous file, which the old recorder may have written meanwhile.
                try Self.refuseOldFormat(in: directory)
                try Self.terminateLastLine(file, size: position.size)
                guard renameat(dir.raw, Self.currentName, dir.raw, Self.previousName) == 0
                else { throw JournalError.system(operation: "rotation", code: errno) }
                file = try Self.openFile(Self.currentName, in: dir, flags: O_RDWR | O_CREAT | O_EXCL | O_APPEND)
                position = try Self.position(file)
                last = position
                for line in lines { try Self.write(line, to: file) }
                last = try Self.position(file)
                return AppendResult(rotated: true, foreignWrite: foreignWrite)
            }

            try Self.terminateLastLine(file, size: position.size)
            for line in lines { try Self.write(line, to: file) }
            last = try Self.position(file)
            return AppendResult(rotated: false, foreignWrite: foreignWrite)
        }
    }

    /// Fails if either file holds a record in format version 1. A missing folder is fine and is not created.
    private static func refuseOldFormat(in directory: URL) throws {
        // As the recorder encodes it. Inside a string value, the quotation marks would be escaped.
        let version1 = Data(#""schema":1,"#.utf8), current = Data("\"schema\":\(Record.currentSchema),".utf8), decoder = JSONDecoder()
        guard let dir = try JournalReader.existing({ try openDirectory(directory, create: false) }) else { return }
        for name in [previousName, currentName] {
            guard let file = try JournalReader.existing({ try openFile(name, in: dir, flags: O_RDONLY) }) else { continue }
            let content = try FileHandle(fileDescriptor: file.raw, closeOnDealloc: false).readToEnd() ?? Data()
            for line in content.split(separator: 0x0A) {
                // Decoding is slow, so it is only for lines that this version did not write. The first check also finds a cut-off line.
                if line.range(of: version1) != nil || line.range(of: current) == nil && JournalReader.schema(of: line, decoder) == 1 {
                    throw JournalError.oldFormat
                }
            }
        }
    }

    // MARK: - File access

    final class Descriptor {
        let raw: Int32
        init(_ raw: Int32) { self.raw = raw }
        deinit { close(raw) }
    }

    /// Whether `path` leads to this folder in `~/Library/Logs`, however it is written. Opens nothing.
    private static func isInLogs(_ path: String, _ name: String) -> Bool {
        func real(_ url: URL) -> String { url.resolvingSymlinksInPath().path.lowercased() }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/" + name)
        return real(URL(fileURLWithPath: path)) == real(folder)
    }

    static func openDirectory(_ url: URL, create: Bool) throws -> Descriptor {
        // A trailing slash would make O_NOFOLLOW follow a link.
        var path = url.path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        if isInLogs(path, sharedFolderName) { throw JournalError.sharedFolder }
        if isInLogs(path, OldRecorder.programName) { throw JournalError.oldFolder }
        let parent = (path as NSString).deletingLastPathComponent
        if create { try? FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true) }
        let shared = (parent as NSString).lastPathComponent == sharedFolderName ? try openSharedFolder(parent) : nil
        // Relative to the folder that was checked, so that it cannot be swapped for another one in between.
        let base = shared?.raw ?? AT_FDCWD
        if shared != nil { path = (path as NSString).lastPathComponent }
        defer { withExtendedLifetime(shared) {} }
        if create, mkdirat(base, path, 0o700) != 0, errno != EEXIST { throw JournalError.system(operation: "folder creation", code: errno) }
        let fd = openat(base, path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw openError("the journal folder") }
        let dir = Descriptor(fd)
        try secure(dir, type: S_IFDIR, mode: 0o700, name: "the journal folder")
        return dir
    }

    static func openSharedFolder(_ path: String) throws -> Descriptor {
        let name = "the \(sharedFolderName) log folder"
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw openError(name) }
        let folder = Descriptor(fd)
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw JournalError.system(operation: "stat", code: errno) }
        guard info.st_uid == geteuid() else { throw JournalError.unsafePath(name) }
        return folder
    }

    static func openFile(_ name: String, in dir: Descriptor, flags: Int32) throws -> Descriptor {
        // O_NONBLOCK keeps a planted FIFO from hanging the open; it has no effect on regular files.
        var fd = openat(dir.raw, name, flags | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        // macOS can report ENOENT when several processes create the same file at once. The retry then opens it.
        for _ in 0 ..< 50 where fd < 0 && errno == ENOENT && flags & O_CREAT != 0 {
            usleep(1_000)
            fd = openat(dir.raw, name, flags | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        }
        guard fd >= 0 else { throw openError(name) }
        let file = Descriptor(fd)
        try secure(file, type: S_IFREG, mode: 0o600, name: name)
        return file
    }

    private static func openError(_ name: String) -> JournalError {
        let code = errno
        return code == ELOOP || code == ENOTDIR || code == EISDIR || code == ENXIO
            ? .unsafePath(name) : .system(operation: "open", code: code)
    }

    private static func secure(_ file: Descriptor, type: mode_t, mode: mode_t, name: String) throws {
        var info = stat()
        guard fstat(file.raw, &info) == 0 else { throw JournalError.system(operation: "stat", code: errno) }
        guard info.st_mode & S_IFMT == type, info.st_uid == geteuid() else { throw JournalError.unsafePath(name) }
        if info.st_mode & 0o7777 != mode, fchmod(file.raw, mode) != 0 {
            throw JournalError.system(operation: "permission change", code: errno)
        }
    }

    /// Polls, so that a stopped lock holder cannot hang the caller forever.
    static func lock(_ file: Descriptor, _ operation: Int32) throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while flock(file.raw, operation | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { throw JournalError.system(operation: "lock", code: errno) }
            guard ContinuousClock.now < deadline else { throw JournalError.lockTimeout }
            usleep(2_000)
        }
    }

    private static func position(_ file: Descriptor) throws -> Position {
        var info = stat()
        guard fstat(file.raw, &info) == 0 else { throw JournalError.system(operation: "stat", code: errno) }
        return Position(device: info.st_dev, inode: info.st_ino, size: info.st_size)
    }

    /// Ends a line left unfinished by a crashed writer, so the damage stays on that line.
    private static func terminateLastLine(_ file: Descriptor, size: off_t) throws {
        guard size > 0 else { return }
        var byte: UInt8 = 0
        guard pread(file.raw, &byte, 1, size - 1) == 1 else { throw JournalError.system(operation: "read", code: errno) }
        if byte != 0x0A { try write(Data([0x0A]), to: file) }
    }

    /// One write call per line. A short write is undone, so a full disk leaves no partial line.
    private static func write(_ line: Data, to file: Descriptor) throws {
        let start = try position(file).size
        while true {
            let written = line.withUnsafeBytes { Darwin.write(file.raw, $0.baseAddress, $0.count) }
            if written == line.count { return }
            let code = written < 0 ? errno : ENOSPC
            if written < 0, code == EINTR { continue }
            if written > 0 { ftruncate(file.raw, start) }
            throw JournalError.system(operation: "write", code: code)
        }
    }
}
