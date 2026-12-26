import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings

/// The folder with the logs. It is the only place where this program deletes one, and it touches nothing else there.
public struct LogFolder: Sendable {
    public enum Last: Equatable, Sendable {
        case none
        case unreadable(path: String)
        case found(path: String, text: Data)
    }

    public static let standard = LogFolder(path: Folders.logs)
    static let mostLogs = 50

    public let path: String

    init(path: String) { self.path = path }

    /// The time comes first, so that the names sort by it. It is in UTC, because the owner travels.
    static func name(tool: String, date: Date, pid: Int32) -> String { "\(stamp(date))-\(tool)-\(pid).log" }

    static func stamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let time = String(
            format: "%02d%02d%02d.%03d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0,
            (parts.nanosecond ?? 0) / 1_000_000)
        return "\(day)T\(time)Z"
    }

    static func isLogName(_ name: String) -> Bool {
        name.wholeMatch(of: /[0-9]{8}T[0-9]{6}\.[0-9]{3}Z-(parktest|gather-windows)-[0-9]{1,10}\.log/) != nil
    }

    /// Makes the folder if it is missing. Nil if that fails, for a link, and for a folder of another account. The one
    /// above it is shared with other programs, so it stays as it is if it is there.
    func openForWriting() -> Int32? {
        // ~/Library/Logs is there on every Mac that was used, but not in a new home folder.
        let shared = (path as NSString).deletingLastPathComponent
        let logs = (shared as NSString).deletingLastPathComponent
        for folder in [(logs as NSString).deletingLastPathComponent, logs, shared, path] { mkdir(folder, 0o700) }
        guard let folder = open() else { return nil }
        var about = stat()
        // Closed to others, but one that the owner made read-only stays so.
        guard fstat(folder, &about) == 0, about.st_uid == geteuid(), fchmod(folder, about.st_mode & 0o700) == 0 else {
            close(folder)
            return nil
        }
        return folder
    }

    /// Never through a link.
    private func open() -> Int32? {
        let folder = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        return folder >= 0 ? folder : nil
    }

    /// Newest first. The clock can have been set back, so the names do not decide. macOS numbers the files of a disk
    /// in the order in which they were made. Only files that look like a log and belong to this account. Nil if macOS does not list them.
    private static func logs(in folder: Int32) -> [String]? {
        // Reading moves a position, which a copy of the descriptor would share.
        let own = openat(folder, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard own >= 0 else { return nil }
        guard let list = fdopendir(own) else {
            close(own)
            return nil
        }
        defer { closedir(list) }
        var logs: [(name: String, number: UInt64)] = []
        guard let names = names(in: list) else { return nil }
        for name in names {
            var about = stat()
            guard isLogName(name), fstatat(folder, name, &about, AT_SYMLINK_NOFOLLOW) == 0,
                about.st_mode & S_IFMT == S_IFREG, about.st_uid == geteuid()
            else { continue }
            logs.append((name, about.st_ino))
        }
        return logs.sorted { $0.number > $1.number }.map(\.name)
    }

    /// Nil, with the reason in `errno`, if macOS does not list them all.
    static func names(in list: UnsafeMutablePointer<DIR>) -> [String]? {
        var names: [String] = []
        errno = 0
        while let entry = readdir(list) {
            names.append(withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            })
            errno = 0
        }
        return errno == 0 ? names : nil
    }

    /// Keeps the newest ones, and always the one of this run.
    static func deleteOldLogs(in folder: Int32, except own: String) {
        let logs = (logs(in: folder) ?? []).filter { name in
            guard name != own else { return false }
            let file = openLog(name, in: folder)
            guard file >= 0 else { return false }
            defer { close(file) }
            return hasMarker(file)
        }
        for name in logs.dropFirst(mostLogs - 1) { unlinkat(folder, name, 0) }
    }

    /// Whether it starts with the marker of `RunLog`. A file of the owner can have the name of a log. This does
    /// not move the position for reading.
    private static func hasMarker(_ file: Int32) -> Bool {
        let marker = Array(RunLog.marker.utf8)
        var bytes = [UInt8](repeating: 0, count: marker.count)
        return pread(file, &bytes, bytes.count, 0) == marker.count && bytes == marker
    }

    private static func openLog(_ name: String, in folder: Int32) -> Int32 {
        openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    }

    /// Changes nothing, and does not make the folder.
    public func last() -> Last {
        guard let folder = open() else { return errno == ENOENT ? .none : .unreadable(path: path) }
        defer { close(folder) }
        guard let names = Self.logs(in: folder) else { return .unreadable(path: path) }
        for name in names {
            let file = Self.openLog(name, in: folder)
            guard file >= 0 else { return .unreadable(path: path + "/" + name) }
            let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
            guard Self.hasMarker(file) else { continue }
            guard let text = try? handle.readToEnd() else { return .unreadable(path: path + "/" + name) }
            return .found(path: path + "/" + name, text: text)
        }
        return .none
    }
}

extension LogFolder.Last {
    /// The whole answer of `parktest log`.
    public func answer(for folder: LogFolder) -> (text: String, status: Int32) {
        switch self {
        case .none: ("There is no log in \(folder.path)", 0)
        case .unreadable(let path): ("The log could not be read: \(path)", 2)
        case .found(let path, let text): ("\(path)\n\n\(String(decoding: text, as: UTF8.self))", 0)
        }
    }
}
