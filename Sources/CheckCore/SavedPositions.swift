import Foundation

/// The one file that `save` writes and `compare` deletes. Only the owner's account can read it.
public struct SavedPositions: Sendable {
    public enum Problem: Error, Equatable {
        case nothingSaved, unreadable, noWindowList
    }

    let path: String

    public init(path: String) { self.path = path }

    public func save(_ windows: [Window]) throws {
        let data = try JSONEncoder().encode(windows)
        // Written next to it and then renamed, so that `compare` never finds half a file.
        let new = "\(path).\(UUID().uuidString)"
        // O_EXCL refuses a file or link that something else put there.
        let file = open(new, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard file >= 0 else { throw CocoaError(.fileWriteUnknown) }
        do {
            try FileHandle(fileDescriptor: file, closeOnDealloc: true).write(contentsOf: data)
            try alone { guard rename(new, path) == 0 else { throw CocoaError(.fileWriteUnknown) } }
        } catch {
            unlink(new)
            throw error
        }
    }

    /// Deletes the file only if `deliver` says that the report was shown, or if it can never be understood.
    @MainActor public func compare(
        with windows: () -> [Window]?, deliver: (CheckReport) -> Bool
    ) throws(Problem) {
        let file = open(path, O_RDONLY)
        guard file >= 0 else { throw errno == ENOENT ? .nothingSaved : .unreadable }
        // Stays open until the end, so that no newer file can get the same number.
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        guard let data = try? handle.readToEnd() ?? Data() else { throw .unreadable }
        guard let saved = try? JSONDecoder().decode([Window].self, from: data) else {
            try? alone { delete(ifStill: handle) }
            throw .unreadable
        }
        guard let windows = windows() else { throw .noWindowList }
        if deliver(Comparison(before: saved, after: windows).report) { try? alone { delete(ifStill: handle) } }
    }

    /// No `save` can put a new file in place while `compare` deletes the old one. Only waits for such a moment.
    /// The lock file stays, and means nothing by itself.
    private func alone(_ change: () throws -> Void) throws {
        let lock = open("\(path).lock", O_RDWR | O_CREAT | O_EXLOCK | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(lock) }
        try change()
    }

    /// Another `save` can have replaced the file meanwhile. That one is kept.
    private func delete(ifStill file: FileHandle) {
        var read = stat()
        var current = stat()
        guard fstat(file.fileDescriptor, &read) == 0, lstat(path, &current) == 0,
            read.st_ino == current.st_ino, read.st_dev == current.st_dev
        else { return }
        unlink(path)
    }
}
