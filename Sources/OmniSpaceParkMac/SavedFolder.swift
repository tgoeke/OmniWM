import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Synchronization
import TestAppCore

/// Writes the saved positions, in a private folder. Only `LogFile` writes anything else. It replaces, moves and
/// deletes only the file that it read or saved last.
final class SavedFolder: Sendable {
    static let standard = SavedFolder(path: Folders.savedPositions)

    let path: String
    /// The one that the files must belong to.
    private let account: uid_t
    var file: String { path + "/parktest-positions.json" }
    /// The one that was read or saved last. Nil if there should be none.
    private let known = Mutex<Identity?>(nil)

    /// Only for tests: other programs can do something at these moments.
    enum Moment { case beforeCheck, afterCheck, beforeOpening }
    private let reached: @Sendable (Moment) -> Void

    init(path: String, account: uid_t = geteuid(), reached: @escaping @Sendable (Moment) -> Void = { _ in }) {
        (self.path, self.account, self.reached) = (path, account, reached)
    }

    /// Changes with what is in the file, its owner and who may open it.
    private struct Identity: Equatable {
        let device: dev_t
        let number: ino_t
        let size: off_t
        let owner: uid_t
        let changed: [Int]

        init(_ about: stat) {
            (device, number, size, owner) = (about.st_dev, about.st_ino, about.st_size, about.st_uid)
            changed = [about.st_ctimespec.tv_sec, about.st_ctimespec.tv_nsec]
        }
    }

    /// Whether there is another file than the one that was read or saved last, or that one has changed or gone since.
    /// Asked right before each change. What happens between the two cannot be noticed every time.
    private var isOther: Bool {
        reached(.beforeCheck)
        defer { reached(.afterCheck) }
        return switch SavedPlace(of: file) {
        case .absent: known.withLock { $0 } != nil
        case .present(let about): known.withLock { $0 } != Identity(about)
        case .unknown: true
        }
    }

    // MARK: Saving and deleting

    /// A crash at any moment leaves the earlier file or the new one, never a part of one.
    func save(_ data: Data) -> SavedChange {
        guard makePrivate() else { return .failed }
        // A name of its own, because somebody can have given any other name to a file that is still needed.
        let newFile = "\(file).\(UUID().uuidString).new"
        let new = open(newFile, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard new >= 0 else { return .failed }
        defer { close(new) }
        guard fchmod(new, 0o600) == 0, write(data, to: new), fsync(new) == 0 else {
            unlink(newFile)
            return .failed
        }
        let isFirst = known.withLock { $0 } == nil
        if isOther {
            unlink(newFile)
            return .replaced
        }
        guard renamex_np(newFile, file, isFirst ? UInt32(RENAME_EXCL) : 0) == 0 else {
            let error = errno
            unlink(newFile)
            return error == EEXIST ? .replaced : .failed
        }
        // From the open file, because another one can have its name by now.
        var about = stat()
        let identity = fstat(new, &about) == 0 ? Identity(about) : nil
        known.withLock { $0 = identity }
        let folder = open(path, O_RDONLY | O_CLOEXEC)
        defer { close(folder) }
        // Without it, the disk may not keep the new name. The first save comes before any window is hidden, so it fails.
        // A later one is in place, and the windows it leaves out are back.
        return fsync(folder) == 0 || !isFirst ? .done : .failed
    }

    func delete() -> SavedChange {
        if isOther { return .replaced }
        guard known.withLock({ $0 }) != nil else { return .done }
        guard unlink(file) == 0 else { return errno == ENOENT ? .replaced : .failed }
        known.withLock { $0 = nil }
        return .done
    }

    /// Also gives the path where the file is now. The new name has the time. If a file has it, it also gets a number,
    /// so none is replaced.
    func setAside(at date: Date) -> (change: SavedChange, path: String) {
        let stamp = LogFolder.stamp(date)
        for count in 1... {
            let aside = "\(path)/parktest-positions-unusable-\(stamp)\(count > 1 ? "_\(count)" : "").json"
            // Each time, because the file can be another one since the last try.
            if isOther { return (.replaced, file) }
            // Fails if the name is taken, also by another program at the same moment.
            if renamex_np(file, aside, UInt32(RENAME_EXCL)) == 0 {
                known.withLock { $0 = nil }
                return (.done, aside)
            }
            let error = errno
            if error == ENOENT, known.withLock({ $0 }) != nil { return (.replaced, file) }
            guard error == EEXIST else { break }
        }
        return (.failed, file)
    }

    /// Refuses a link, and a folder of another account. The one above it is shared with other programs, so it is made
    /// if it is missing, and stays as it is if it is there.
    private func makePrivate() -> Bool {
        mkdir((path as NSString).deletingLastPathComponent, 0o700)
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

    // MARK: Reading

    /// Nil if nothing is saved.
    func read() throws(Unreadable) -> Data? {
        let place = SavedPlace(of: file)
        if case .unknown(let reason) = place { throw Unreadable(reason: reason) }
        reached(.beforeOpening)
        let found = try read(file)
        if found == nil, case .present = place { throw Unreadable(reason: "it was moved or deleted just now") }
        known.withLock { $0 = found?.identity }
        return found?.data
    }

    /// Whether exactly this is saved. If it is something else, that is still not the file that was saved last.
    func contains(_ data: Data) -> Bool { (try? read(file))?.data == data }

    /// Nil if there is no such file.
    private func read(_ path: String) throws(Unreadable) -> (data: Data, identity: Identity)? {
        // O_NONBLOCK, so that something else than a file cannot stop this program.
        let saved = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        var about = stat()
        guard saved >= 0 else {
            let error = errno
            if error == ENOENT { return nil }
            if lstat(path, &about) == 0 { try confirmIsOwnFile(about) }
            throw Unreadable(reason: SavedPlace.reason(error))
        }
        defer { close(saved) }
        guard fstat(saved, &about) == 0 else { throw Unreadable(reason: SavedPlace.reason(errno)) }
        try confirmIsOwnFile(about)
        let mostBytes = 1_000_000
        guard about.st_size <= mostBytes else { throw Unreadable(reason: "it is larger than \(mostBytes) bytes") }
        var bytes = [UInt8](repeating: 0, count: mostBytes)
        var count = 0
        while count < mostBytes {
            let more = bytes.withUnsafeMutableBytes { Darwin.read(saved, $0.baseAddress! + count, mostBytes - count) }
            if more < 0, errno == EINTR { continue }
            guard more >= 0 else { throw Unreadable(reason: SavedPlace.reason(errno)) }
            if more == 0 { break }
            count += more
        }
        return (Data(bytes.prefix(count)), Identity(about))
    }

    private func confirmIsOwnFile(_ about: stat) throws(Unreadable) {
        guard about.st_mode & S_IFMT == S_IFREG else { throw Unreadable(reason: "it is not an ordinary file") }
        guard about.st_uid == account else { throw Unreadable(reason: "it belongs to another account") }
    }

    /// Without a time, it is the one file that an earlier version set aside.
    private static func isAsideName(_ name: String) -> Bool {
        name.wholeMatch(of: /parktest-positions-unusable(-[0-9]{8}T[0-9]{6}\.[0-9]{3}Z(_[0-9]+)?)?\.json/) != nil
    }

    func setAsideFiles() throws(Unreadable) -> [SetAsideFile] {
        if case .unknown(let reason) = SavedPlace(of: file) { throw Unreadable(reason: reason) }
        guard let list = opendir(path) else {
            if errno == ENOENT { return [] }
            throw Unreadable(reason: SavedPlace.reason(errno))
        }
        defer { closedir(list) }
        guard let names = LogFolder.names(in: list) else { throw Unreadable(reason: SavedPlace.reason(errno)) }
        var files: [SetAsideFile] = []
        for name in names.sorted() where Self.isAsideName(name) {
            let path = path + "/" + name
            do throws(Unreadable) {
                reached(.beforeOpening)
                // It was listed, so without it somebody has moved it just now.
                let found = try read(path)
                files.append(SetAsideFile(path: path, data: found?.data, isGone: found == nil))
            } catch {
                files.append(SetAsideFile(path: path, data: nil))
            }
        }
        return files
    }
}
