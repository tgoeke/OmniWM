import Foundation
import OmniparkCore

/// Writes the saved positions, in a private folder. Only `LogFile` writes anything else.
struct SavedFolder {
    static let standard = SavedFolder(path: URL.applicationSupportDirectory.path + "/omnipark")

    let path: String
    /// The one that the files must belong to.
    var account = geteuid()
    var file: String { path + "/parktest-positions.json" }
    private var newFile: String { file + ".new" }
    private static let asideName = "parktest-positions-unusable"

    /// A crash at any moment leaves the earlier file or the new one, never a part of one.
    func save(_ data: Data) -> Bool {
        guard makePrivate() else { return false }
        unlink(newFile)
        let new = open(newFile, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard new >= 0 else { return false }
        let isWritten = fchmod(new, 0o600) == 0 && write(data, to: new) && fsync(new) == 0
        guard close(new) == 0, isWritten, rename(newFile, file) == 0 else {
            unlink(newFile)
            return false
        }
        let folder = open(path, O_RDONLY | O_CLOEXEC)
        defer { close(folder) }
        return fsync(folder) == 0
    }

    func read() throws(Unreadable) -> Data? { try read(file) }

    /// Nil if there is no such file.
    private func read(_ path: String) throws(Unreadable) -> Data? {
        // O_NONBLOCK, so that something else than a file cannot stop this program.
        let saved = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard saved >= 0 else {
            let error = errno
            if error == ENOENT { return nil }
            var about = stat()
            if lstat(path, &about) == 0 { try confirmIsOwnFile(about) }
            throw Self.failed(error)
        }
        defer { close(saved) }
        var about = stat()
        guard fstat(saved, &about) == 0 else { throw Self.failed(errno) }
        try confirmIsOwnFile(about)
        let mostBytes = 1_000_000
        guard about.st_size <= mostBytes else { throw Unreadable(reason: "it is larger than \(mostBytes) bytes") }
        var bytes = [UInt8](repeating: 0, count: mostBytes)
        var count = 0
        while count < mostBytes {
            let more = bytes.withUnsafeMutableBytes { Darwin.read(saved, $0.baseAddress! + count, mostBytes - count) }
            if more < 0, errno == EINTR { continue }
            guard more >= 0 else { throw Self.failed(errno) }
            if more == 0 { break }
            count += more
        }
        return Data(bytes.prefix(count))
    }

    private func confirmIsOwnFile(_ about: stat) throws(Unreadable) {
        guard about.st_mode & S_IFMT == S_IFREG else { throw Unreadable(reason: "it is not an ordinary file") }
        guard about.st_uid == account else { throw Unreadable(reason: "it belongs to another account") }
    }

    private static func failed(_ error: Int32) -> Unreadable {
        Unreadable(reason: [EACCES, EPERM].contains(error) ? "this account may not open it" : "macOS gave error \(error)")
    }

    func delete() -> Bool {
        unlink(newFile)
        return unlink(file) == 0 || errno == ENOENT
    }

    /// Under a new name with the time. If a file has that name, the next millisecond is tried, so none is replaced.
    func setAside(at date: Date) -> String? {
        for more in 0..<1000 {
            let offset = Double(more) / 1000
            let aside = "\(path)/\(Self.asideName)-\(LogFolder.stamp(date.addingTimeInterval(offset))).json"
            // Fails if the name is taken, also by another program at the same moment.
            if renamex_np(file, aside, UInt32(RENAME_EXCL)) == 0 { return aside }
            guard errno == EEXIST else { return nil }
        }
        return nil
    }

    /// Also the one file that an earlier version set aside under a fixed name.
    func setAsideFiles() throws(Unreadable) -> [SetAsideFile] {
        guard let list = opendir(path) else {
            let error = errno
            if error == ENOENT { return [] }
            throw Self.failed(error)
        }
        defer { closedir(list) }
        guard let names = LogFolder.names(in: list) else { throw Self.failed(errno) }
        var files: [SetAsideFile] = []
        for name in names.sorted() where name.hasPrefix(Self.asideName) {
            let path = path + "/" + name
            do throws(Unreadable) {
                // Nil if somebody has moved it just now.
                if let data = try read(path) { files.append(SetAsideFile(path: path, data: data)) }
            } catch {
                files.append(SetAsideFile(path: path, data: nil))
            }
        }
        return files
    }

    /// Refuses a link, and a folder of another account.
    private func makePrivate() -> Bool {
        guard mkdir(path, 0o700) == 0 || errno == EEXIST else { return false }
        var about = stat()
        return lstat(path, &about) == 0 && about.st_mode & S_IFMT == S_IFDIR && about.st_uid == geteuid()
            && chmod(path, 0o700) == 0
    }

    private func write(_ data: Data, to file: Int32) -> Bool {
        var rest = Array(data)[...]
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { Darwin.write(file, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return false }
            rest = rest.dropFirst(count)
        }
        return true
    }
}
