import Foundation

/// The folder with the logs. It is the only place where this program deletes one, and it touches nothing else there.
public struct LogFolder: Sendable {
    public enum Last: Equatable, Sendable {
        case none
        case unreadable(path: String)
        case found(path: String, text: Data)
    }

    public static let standard = LogFolder(path: URL.libraryDirectory.path + "/Logs/omnipark")
    static let mostLogs = 50

    public let path: String

    init(path: String) { self.path = path }

    /// The time comes first, so that the names sort by it. It is in UTC, because the owner travels.
    static func name(tool: String, date: Date, pid: Int32) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let time = String(
            format: "%02d%02d%02d.%03d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0,
            (parts.nanosecond ?? 0) / 1_000_000)
        return "\(day)T\(time)Z-\(tool)-\(pid).log"
    }

    static func isLogName(_ name: String) -> Bool {
        name.wholeMatch(of: /[0-9]{8}T[0-9]{6}\.[0-9]{3}Z-(parktest|gather-windows)-[0-9]{1,10}\.log/) != nil
    }

    /// Makes the folder if it is missing. Nil if that fails, for a link, and for a folder of another account.
    func openForWriting() -> Int32? {
        // ~/Library/Logs is there on every Mac that was used, but not in a new home folder.
        let parent = (path as NSString).deletingLastPathComponent
        for folder in [(parent as NSString).deletingLastPathComponent, parent, path] { mkdir(folder, 0o700) }
        guard let folder = open() else { return nil }
        var about = stat()
        guard fstat(folder, &about) == 0, about.st_uid == geteuid(), fchmod(folder, 0o700) == 0 else {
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

    /// Newest first. Only files that look like a log and belong to this account. Nil if macOS does not list them.
    private static func logs(in folder: Int32) -> [String]? {
        // Reading moves a position, which a copy of the descriptor would share.
        let own = openat(folder, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard own >= 0 else { return nil }
        guard let list = fdopendir(own) else {
            close(own)
            return nil
        }
        defer { closedir(list) }
        var names: [String] = []
        while let entry = readdir(list) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            var about = stat()
            guard isLogName(name), fstatat(folder, name, &about, AT_SYMLINK_NOFOLLOW) == 0,
                about.st_mode & S_IFMT == S_IFREG, about.st_uid == geteuid()
            else { continue }
            names.append(name)
        }
        return names.sorted(by: >)
    }

    /// Keeps the newest ones, and always the one of this run, even if the clock was changed.
    static func deleteOldLogs(in folder: Int32, except own: String) {
        for name in (logs(in: folder) ?? []).filter({ $0 != own }).dropFirst(mostLogs - 1) { unlinkat(folder, name, 0) }
    }

    /// Changes nothing, and does not make the folder.
    public func last() -> Last {
        guard let folder = open() else { return errno == ENOENT ? .none : .unreadable(path: path) }
        defer { close(folder) }
        guard let names = Self.logs(in: folder) else { return .unreadable(path: path) }
        guard let name = names.first else { return .none }
        let file = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return .unreadable(path: path + "/" + name) }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        guard let text = try? handle.readToEnd() ?? Data() else { return .unreadable(path: path + "/" + name) }
        return .found(path: path + "/" + name, text: text)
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
