import Foundation
import OmniparkCore

/// The only place where a library writes a file: the saved positions, in a private folder.
struct SavedFolder {
    static let standard = SavedFolder(path: URL.applicationSupportDirectory.path + "/omnipark")

    let path: String
    var file: String { path + "/parktest-positions.json" }
    private var newFile: String { file + ".new" }
    private var asideFile: String { path + "/parktest-positions-unusable.json" }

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

    func read() throws(Unreadable) -> Data? {
        // O_NONBLOCK, so that something else than a file cannot stop this program.
        let saved = open(file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard saved >= 0 else {
            if errno == ENOENT { return nil }
            throw Unreadable()
        }
        defer { close(saved) }
        var about = stat()
        let mostBytes = 1_000_000
        guard fstat(saved, &about) == 0, about.st_mode & S_IFMT == S_IFREG, about.st_uid == geteuid(),
            about.st_size <= mostBytes
        else { throw Unreadable() }
        var bytes = [UInt8](repeating: 0, count: mostBytes)
        var count = 0
        while count < mostBytes {
            let more = bytes.withUnsafeMutableBytes { Darwin.read(saved, $0.baseAddress! + count, mostBytes - count) }
            if more < 0, errno == EINTR { continue }
            guard more >= 0 else { throw Unreadable() }
            if more == 0 { break }
            count += more
        }
        return Data(bytes.prefix(count))
    }

    func delete() -> Bool {
        unlink(newFile)
        return unlink(file) == 0 || errno == ENOENT
    }

    /// Replaces a file that was set aside before.
    func setAside() -> String? { rename(file, asideFile) == 0 ? asideFile : nil }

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
