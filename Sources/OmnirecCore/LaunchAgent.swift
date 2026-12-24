import Darwin
import Foundation

public enum LaunchAgentError: Error, Equatable, CustomStringConvertible {
    case foreignPlist(String)
    case notExecutable(String)
    case cannotWrite(String)
    case cannotRemove(String)
    case launchctl(action: String, status: Int32?)

    public var description: String {
        switch self {
        case .foreignPlist(let path): "\(path) exists but was not written by omnirec, so it was left alone"
        case .notExecutable(let path): "\(path) is not an executable file"
        case .cannotWrite(let path): "cannot write \(path)"
        case .cannotRemove(let path): "cannot remove \(path)"
        case .launchctl(let action, let status): "launchctl \(action) failed" + (status.map { " with status \($0)" } ?? "")
        }
    }
}

/// The per-user LaunchAgent that runs `omnirec run`. It runs the executable where it already is and copies nothing.
public struct LaunchAgent: Sendable {
    public static let label = "com.summitcodeworks.omnirec"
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
        var info = stat()
        // lstat: a symbolic link is managed by something else, even if its target looks like ours.
        guard lstat(plist.path, &info) == 0 else { return .notInstalled }
        guard info.st_mode & S_IFMT == S_IFREG, let data = try? Data(contentsOf: plist),
              let content = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              content["Label"] as? String == Self.label, let arguments = content["ProgramArguments"] as? [String],
              arguments.count == 2, arguments[1] == "run", (arguments[0] as NSString).lastPathComponent == "omnirec"
        else { return .foreign }
        return .installed
    }

    /// Installs or updates the agent, then starts it.
    public func install(executable: String) throws {
        guard state != .foreign else { throw LaunchAgentError.foreignPlist(plist.path) }
        var isFolder: ObjCBool = false
        guard executable.hasPrefix("/"), (executable as NSString).lastPathComponent == "omnirec",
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
    private var isLoaded: Bool { launchctl(["print", "\(domain)/\(Self.label)"]) == .exited(0) }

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
