import Foundation

/// The one file that `save` writes and `compare` deletes. Only the owner's account can read it.
public struct SavedPositions {
    let path: String

    public init(path: String) { self.path = path }

    public func save(_ windows: [Window]) throws {
        let data = try JSONEncoder().encode(windows)
        try? FileManager.default.removeItem(atPath: path)
        // O_EXCL refuses a file or link that something else put there.
        let file = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard file >= 0 else { throw CocoaError(.fileWriteUnknown) }
        try FileHandle(fileDescriptor: file, closeOnDealloc: true).write(contentsOf: data)
    }

    /// Nil if nothing was saved. The file is deleted even if it cannot be understood.
    public func take() throws -> [Window]? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        defer { try? FileManager.default.removeItem(atPath: path) }
        return try JSONDecoder().decode([Window].self, from: Data(contentsOf: URL(filePath: path)))
    }
}
