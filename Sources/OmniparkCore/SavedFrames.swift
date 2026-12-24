import CoreGraphics
import Foundation

/// Where windows were before parktest touched them. It holds no titles.
public struct SavedFrames: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        public var windowID: UInt32, pid: Int32, bundleID: String, app: String, frame: CGRect
        public init(windowID: UInt32, pid: Int32, bundleID: String, app: String, frame: CGRect) {
            (self.windowID, self.pid, self.bundleID, self.app, self.frame) = (windowID, pid, bundleID, app, frame)
        }
    }

    /// Window numbers are only valid until the Mac restarts.
    public var bootSession: String
    public var savedAt: Date
    public var windows: [Window]
    public init(bootSession: String, savedAt: Date, windows: [Window]) {
        (self.bootSession, self.savedAt, self.windows) = (bootSession, savedAt, windows)
    }
}

/// A JSON file that only the owner can read, written completely or not at all.
public struct PrivateFile<Value: Codable>: Sendable {
    public let url: URL
    public init(_ url: URL) { self.url = url }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    public func write(_ value: Value) throws {
        let data = try JSONEncoder().encode(value)
        try Folders.create(url.deletingLastPathComponent())
        let temporary = url.path + ".new"
        unlink(temporary)
        let fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        guard rename(temporary, url.path) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    }

    /// nil if there is no file. Throws if it cannot be read.
    public func read() throws -> Value? {
        guard exists else { return nil }
        return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    public func remove() throws { if exists { try FileManager.default.removeItem(at: url) } }
}

public struct Folders: Sendable {
    public let state: URL, logs: URL

    /// `OMNIPARK_DIR` puts everything in one folder, for tests.
    public init(environment: [String: String] = ProcessInfo.processInfo.environment, home: URL = URL(fileURLWithPath: NSHomeDirectory())) {
        if let override = environment["OMNIPARK_DIR"], !override.isEmpty {
            (state, logs) = (URL(fileURLWithPath: override), URL(fileURLWithPath: override))
        } else {
            state = home.appendingPathComponent("Library/Application Support/omnipark")
            logs = home.appendingPathComponent("Library/Logs/omnipark")
        }
    }

    public var frames: PrivateFile<SavedFrames> { .init(state.appendingPathComponent("saved-frames.json")) }
    /// The physical displays before the last test, so that `plan` can say whether they are still the same.
    public var displays: PrivateFile<[DisplayState]> { .init(state.appendingPathComponent("displays-before.json")) }
    public var lock: URL { state.appendingPathComponent("lock") }

    static func create(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
}

/// Finds gather-windows, which must be available before a test starts.
public enum RescueCommand {
    public static func locate(executable: URL, path: String, home: URL, isExecutable: (String) -> Bool) -> String? {
        let folders = [executable.resolvingSymlinksInPath().deletingLastPathComponent().path]
            + path.split(separator: ":").map(String.init) + [home.appendingPathComponent(".local/bin").path]
        return folders.map { $0 + "/gather-windows" }.first(where: isExecutable)
    }
}
