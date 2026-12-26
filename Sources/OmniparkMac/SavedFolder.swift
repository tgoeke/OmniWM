import Foundation
import OmniparkCore
import Synchronization

/// Writes the saved positions, in a private folder. Only `LogFile` writes anything else. It replaces and deletes
/// only the file that it read or saved last, because somebody can put another one there at any time.
struct SavedFolder: Sendable {
    static let standard = SavedFolder(path: URL.applicationSupportDirectory.path + "/omnipark")

    let path: String
    /// The one that the files must belong to.
    var account = geteuid()
    var file: String { path + "/" + Self.name }
    private static let name = "parktest-positions.json"
    private static let newName = name + ".new"
    private static let asideName = "parktest-positions-unusable"
    /// The one that was read or saved last. Copies of this value share it.
    private let known = Known()

    private final class Known: Sendable {
        private let value = Mutex<Identity?>(nil)
        var file: Identity? {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    /// Stays the same when the file gets another name, and changes with what is in it.
    private struct Identity: Equatable {
        let device: dev_t
        let number: ino_t
        let size: off_t
        let changed: [Int]

        init(_ about: stat) {
            (device, number, size) = (about.st_dev, about.st_ino, about.st_size)
            changed = [about.st_mtimespec.tv_sec, about.st_mtimespec.tv_nsec]
        }

        /// Nil, with the reason in `errno`, if macOS does not say.
        init?(of name: String, in folder: Int32) {
            var about = stat()
            guard fstatat(folder, name, &about, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
            self.init(about)
        }
    }

    // MARK: Reading

    /// Nil if nothing is saved.
    func read() throws(Unreadable) -> Data? {
        var found: (data: Data, identity: Identity)?
        if let folder = try open() {
            defer { close(folder) }
            found = try read(Self.name, in: folder)
        }
        known.file = found?.identity
        return found?.data
    }

    /// Never through a link, because the files behind it can be a copy that must stay as it is. Nil if there is no folder.
    private func open() throws(Unreadable) -> Int32? {
        let folder = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if folder >= 0 { return folder }
        let error = errno
        var about = stat()
        if error == ENOENT {
            // A link further up can lead to a disk that is not there now.
            var place = path
            while lstat(place, &about) != 0, errno == ENOENT, place != "/" {
                place = (place as NSString).deletingLastPathComponent
            }
            if about.st_mode & S_IFMT == S_IFLNK, stat(place, &about) != 0 {
                throw Unreadable(reason: "a link to their folder leads to nothing")
            }
            return nil
        }
        if lstat(path, &about) == 0, about.st_mode & S_IFMT != S_IFDIR {
            throw Unreadable(reason: about.st_mode & S_IFMT == S_IFLNK ? "their folder is a link" : "something else has the name of their folder")
        }
        throw Self.failed(error)
    }

    /// Nil if there is no such file.
    private func read(_ name: String, in folder: Int32) throws(Unreadable) -> (Data, Identity)? {
        // O_NONBLOCK, so that something else than a file cannot stop this program.
        let saved = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard saved >= 0 else {
            let error = errno
            if error == ENOENT { return nil }
            var about = stat()
            if fstatat(folder, name, &about, AT_SYMLINK_NOFOLLOW) == 0 { try confirmIsOwnFile(about) }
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
        return (Data(bytes.prefix(count)), Identity(about))
    }

    private func confirmIsOwnFile(_ about: stat) throws(Unreadable) {
        guard about.st_mode & S_IFMT == S_IFREG else { throw Unreadable(reason: "it is not an ordinary file") }
        guard about.st_uid == account else { throw Unreadable(reason: "it belongs to another account") }
    }

    private static func failed(_ error: Int32) -> Unreadable {
        Unreadable(reason: [EACCES, EPERM].contains(error) ? "this account may not open it" : "macOS gave error \(error)")
    }

    // MARK: Saving and deleting

    /// A crash at any moment leaves the earlier file or the new one, never a part of one.
    func save(_ data: Data) -> Bool {
        guard let folder = openPrivate() else { return false }
        defer { close(folder) }
        unlinkat(folder, Self.newName, 0)
        let new = openat(folder, Self.newName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard new >= 0 else { return false }
        var about = stat()
        let isWritten = fchmod(new, 0o600) == 0 && write(data, to: new) && fsync(new) == 0 && fstat(new, &about) == 0
        guard close(new) == 0, isWritten else {
            unlinkat(folder, Self.newName, 0)
            return false
        }
        return putNewInPlace(Identity(about), in: folder) && fsync(folder) == 0
    }

    private func putNewInPlace(_ new: Identity, in folder: Int32) -> Bool {
        // Both change their names in one step, so that the old one can be looked at before it is deleted.
        if let old = known.file, renameatx_np(folder, Self.newName, folder, Self.name, UInt32(RENAME_SWAP)) == 0 {
            if Identity(of: Self.newName, in: folder) == old {
                unlinkat(folder, Self.newName, 0)
            } else if moveAside(Self.newName, in: folder, at: Date()) == nil {
                // Back to where it was, because the next save deletes what has the name of the new file.
                if renameatx_np(folder, Self.newName, folder, Self.name, UInt32(RENAME_SWAP)) == 0 {
                    unlinkat(folder, Self.newName, 0)
                }
                return false
            }
            known.file = new
            return true
        }
        guard renameatx_np(folder, Self.newName, folder, Self.name, UInt32(RENAME_EXCL)) == 0 else {
            unlinkat(folder, Self.newName, 0)
            return false
        }
        known.file = new
        return true
    }

    func delete() -> SavedDeletion {
        let folder: Int32
        do throws(Unreadable) {
            guard let found = try open() else { return .deleted }
            folder = found
        } catch {
            return .replaced
        }
        defer { close(folder) }
        guard let current = Identity(of: Self.name, in: folder) else { return errno == ENOENT ? .deleted : .replaced }
        guard let old = known.file, current == old else { return .replaced }
        // Under a new name first, so that no other file can take its place between the look and the deletion.
        guard let aside = moveAside(Self.name, in: folder, at: Date()) else { return .failed }
        let isSame = Identity(of: aside, in: folder) == old
        if isSame, unlinkat(folder, aside, 0) == 0 {
            known.file = nil
            unlinkat(folder, Self.newName, 0)
            return .deleted
        }
        let isBack = renameatx_np(folder, aside, folder, Self.name, UInt32(RENAME_EXCL)) == 0
        return isSame && isBack ? .failed : .replaced
    }

    // MARK: Setting aside

    /// Only the file that was read. Gives its new path.
    func setAside(at date: Date) -> String? {
        guard let old = known.file, let folder = try? open() else { return nil }
        defer { close(folder) }
        guard Identity(of: Self.name, in: folder) == old, let aside = moveAside(Self.name, in: folder, at: date) else { return nil }
        // Another one that came just now goes back, unless there is already a third.
        if Identity(of: aside, in: folder) != old,
            renameatx_np(folder, aside, folder, Self.name, UInt32(RENAME_EXCL)) == 0
        { return nil }
        known.file = nil
        return path + "/" + aside
    }

    /// Gives the new name, with the time. If a file has it, the name also gets a number, so none is replaced.
    private func moveAside(_ name: String, in folder: Int32, at date: Date) -> String? {
        let stamp = LogFolder.stamp(date)
        for count in 1... {
            let aside = "\(Self.asideName)-\(stamp)\(count > 1 ? "_\(count)" : "").json"
            // Fails if the name is taken, also by another program at the same moment.
            if renameatx_np(folder, name, folder, aside, UInt32(RENAME_EXCL)) == 0 { return aside }
            guard errno == EEXIST else { return nil }
        }
        return nil
    }

    /// Without a time, it is the one file that an earlier version set aside.
    private static func isAsideName(_ name: String) -> Bool {
        name.wholeMatch(of: /parktest-positions-unusable(-[0-9]{8}T[0-9]{6}\.[0-9]{3}Z(_[0-9]+)?)?\.json/) != nil
    }

    func setAsideFiles() throws(Unreadable) -> [SetAsideFile] {
        guard let folder = try open() else { return [] }
        guard let list = fdopendir(folder) else {
            let error = errno
            close(folder)
            throw Self.failed(error)
        }
        defer { closedir(list) }
        guard let names = LogFolder.names(in: list) else { throw Self.failed(errno) }
        var files: [SetAsideFile] = []
        for name in names.sorted() where Self.isAsideName(name) {
            let path = path + "/" + name
            do throws(Unreadable) {
                // Nil if somebody has moved it just now.
                if let (data, _) = try read(name, in: folder) { files.append(SetAsideFile(path: path, data: data)) }
            } catch {
                files.append(SetAsideFile(path: path, data: nil))
            }
        }
        return files
    }

    /// Makes the folder if it is missing. Refuses a link, and a folder of another account.
    private func openPrivate() -> Int32? {
        guard mkdir(path, 0o700) == 0 || errno == EEXIST, let folder = try? open() else { return nil }
        var about = stat()
        guard fstat(folder, &about) == 0, about.st_uid == geteuid(), fchmod(folder, 0o700) == 0 else {
            close(folder)
            return nil
        }
        return folder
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
