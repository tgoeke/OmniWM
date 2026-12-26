import Darwin
import Foundation

public enum LaunchAgentError: Error, Equatable, CustomStringConvertible {
    case oldRecorderInstalled(removal: [String])
    case foreignPlist(String)
    case notExecutable(String)
    case cannotWrite(String)
    case cannotRemove(String)
    case launchctl(action: String, status: Int32?)

    public var description: String {
        switch self {
        case .oldRecorderInstalled(let removal): """
            the recorder is still installed under its old name, and two recorders must not run at once. Nothing was installed.
            Remove the old one with:

              \(removal.joined(separator: "\n  "))

            Its recordings are kept. Then run 'osrec install' again.
            """
        case .foreignPlist(let path): "\(path) exists but was not written by osrec, so it was left alone"
        case .notExecutable(let path): "\(path) is not an executable file"
        case .cannotWrite(let path): "cannot write \(path)"
        case .cannotRemove(let path): "cannot remove \(path)"
        case .launchctl(let action, let status): "launchctl \(action) failed" + (status.map { " with status \($0)" } ?? "")
        }
    }
}

/// The per-user LaunchAgent that runs `osrec run`. It runs the executable where it already is and copies nothing.
public struct LaunchAgent: Sendable {
    public static let label = "works.summitcode.omnispacewm.osrec"
    public enum State: String, Sendable { case notInstalled = "not installed", installed, foreign = "a different file is in its place" }

    let folder: URL
    let runner: any ProcessRunning
    let userID: uid_t

    /// `folder` is where the plist goes; tests pass a temporary one.
    public init(folder: URL, runner: any ProcessRunning = ChildProcessRunner(), userID: uid_t = getuid()) {
        (self.folder, self.runner, self.userID) = (folder, runner, userID)
    }

    public static func defaultFolder() -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    public var plist: URL { folder.appendingPathComponent(Self.label + ".plist") }

    public var state: State {
        guard Self.exists(plist) else { return .notInstalled }
        return Self.program(in: plist, label: Self.label, name: "osrec") == nil ? .foreign : .installed
    }

    /// lstat: a symbolic link is managed by something else, even if its target looks like ours.
    private static func exists(_ plist: URL) -> Bool {
        var info = stat()
        return lstat(plist.path, &info) == 0
    }

    /// The program that a login item written by the recorder runs, or nil if something else wrote the file.
    private static func program(in plist: URL, label: String, name: String) -> String? {
        var info = stat()
        guard lstat(plist.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, let data = try? Data(contentsOf: plist),
              let content = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              content["Label"] as? String == label, let arguments = content["ProgramArguments"] as? [String],
              arguments.count == 2, arguments[1] == "run", (arguments[0] as NSString).lastPathComponent == name
        else { return nil }
        return arguments[0]
    }

    /// Fails if the old login item has a file or is running. Changes nothing.
    private func refuseBesideOldRecorder() throws {
        let old = folder.appendingPathComponent(OldRecorder.label + ".plist")
        let exists = Self.exists(old), isLoaded = isLoaded(OldRecorder.label)
        guard exists || isLoaded else { return }
        throw LaunchAgentError.oldRecorderInstalled(removal: OldRecorder.removalCommands(
            plist: old.path, plistExists: exists, program: Self.program(in: old, label: OldRecorder.label, name: OldRecorder.programName),
            service: "\(domain)/\(OldRecorder.label)", isLoaded: isLoaded))
    }

    /// Installs or updates the agent, then starts it.
    public func install(executable: String) throws {
        try refuseBesideOldRecorder()
        guard state != .foreign else { throw LaunchAgentError.foreignPlist(plist.path) }
        var isFolder: ObjCBool = false
        guard executable.hasPrefix("/"), (executable as NSString).lastPathComponent == "osrec",
              FileManager.default.fileExists(atPath: executable, isDirectory: &isFolder), !isFolder.boolValue,
              FileManager.default.isExecutableFile(atPath: executable) else { throw LaunchAgentError.notExecutable(executable) }
        let previous = try? Data(contentsOf: plist)
        let content: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executable, "run"],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ThrottleInterval": 30,
            "LimitLoadToSessionType": "Aqua",
        ]
        try stop()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0).write(to: plist, options: .atomic)
            guard chmod(plist.path, 0o644) == 0 else { throw LaunchAgentError.cannotWrite(plist.path) }
        } catch { throw LaunchAgentError.cannotWrite(plist.path) }

        let end = launchctl(["bootstrap", domain, plist.path])
        guard end == .exited(0) else {
            // Put things back, so a failed install does not start at the next login.
            if let previous {
                try? previous.write(to: plist, options: .atomic)
                _ = launchctl(["bootstrap", domain, plist.path])
            } else {
                unlink(plist.path)
            }
            throw LaunchAgentError.launchctl(action: "bootstrap", status: end.status)
        }
    }

    /// Stops and removes the agent. The journal is kept. Returns false when there was nothing to remove.
    @discardableResult public func uninstall() throws -> Bool {
        switch state {
        case .foreign: throw LaunchAgentError.foreignPlist(plist.path)
        case .notInstalled:
            // The plist may have been deleted by hand while the agent still runs.
            let wasLoaded = isLoaded
            if wasLoaded { try stop() }
            return wasLoaded
        case .installed:
            try stop()
            guard unlink(plist.path) == 0 else { throw LaunchAgentError.cannotRemove(plist.path) }
            return true
        }
    }

    private var domain: String { "gui/\(userID)" }
    private var isLoaded: Bool { isLoaded(Self.label) }
    private func isLoaded(_ label: String) -> Bool { launchctl(["print", "\(domain)/\(label)"]) == .exited(0) }

    private func stop() throws {
        guard isLoaded else { return }
        let end = launchctl(["bootout", "\(domain)/\(Self.label)"])
        if end != .exited(0), isLoaded { throw LaunchAgentError.launchctl(action: "bootout", status: end.status) }
    }

    private func launchctl(_ arguments: [String]) -> ProcessEnd {
        runner.run("/bin/launchctl", arguments, timeoutMs: 15_000, cancel: nil).end
    }
}

private extension ProcessEnd {
    var status: Int32? { if case .exited(let status) = self { status } else { nil } }
}
