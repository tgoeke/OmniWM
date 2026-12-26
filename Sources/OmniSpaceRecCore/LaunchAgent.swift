import Darwin
import Foundation

public enum LaunchAgentError: Error, Equatable, CustomStringConvertible {
    case foreignPlist(String)
    case foreignJob(service: String)
    case notExecutable(String)
    case cannotWrite(String)
    case cannotRemove(String)
    case launchctl(action: String, status: Int32?)
    case unclear

    public var description: String {
        switch self {
        case .foreignPlist(let path): "\(path) exists but was not written by osrec, so it was left alone"
        case .foreignJob(let service): """
            a login item named \(LaunchAgent.label) is loaded, but it does not run osrec, so it was left alone.
            Look at it with 'launchctl print \(service)'
            """
        case .notExecutable(let path): "\(path) is not an executable file"
        case .cannotWrite(let path): "cannot write \(path)"
        case .cannotRemove(let path): "cannot remove \(path)"
        case .unclear: "cannot tell whether osrec is loaded, because launchctl gave no clear answer. The login item was left as it is. Try again"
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
    let refuseIfOldRecorderRuns: @Sendable () throws -> Void

    /// `folder` is where the plist goes; tests pass a temporary one.
    public init(folder: URL, runner: any ProcessRunning = ChildProcessRunner(), userID: uid_t = getuid()) {
        self.init(folder: folder, runner: runner, userID: userID) { try OldRecorder.refuseIfRunning() }
    }

    init(folder: URL, runner: any ProcessRunning, userID: uid_t, refuseIfOldRecorderRuns: @escaping @Sendable () throws -> Void) {
        (self.folder, self.runner, self.userID, self.refuseIfOldRecorderRuns) = (folder, runner, userID, refuseIfOldRecorderRuns)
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
    static func exists(_ plist: URL) -> Bool {
        var info = stat()
        return lstat(plist.path, &info) == 0
    }

    /// The program that a login item written by the recorder runs, or nil if something else wrote the file.
    static func program(in plist: URL, label: String, name: String) -> String? {
        var info = stat()
        guard lstat(plist.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, let data = try? Data(contentsOf: plist),
              let content = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              content["Label"] as? String == label, let arguments = content["ProgramArguments"] as? [String],
              arguments.count == 2, arguments[1] == "run", (arguments[0] as NSString).lastPathComponent == name,
              // launchd runs `Program` instead, if it is there.
              content["Program"].map({ $0 as? String == arguments[0] }) ?? true
        else { return nil }
        return arguments[0]
    }

    /// Fails while the old recorder is installed, loaded or running.
    func refuseBesideOldRecorder() throws {
        try OldRecorder.refuseIfInstalled(folder: folder, domain: domain, launchctl: launchctl)
        try refuseIfOldRecorderRuns()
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
            return try stop()
        case .installed:
            try stop()
            guard unlink(plist.path) == 0 else { throw LaunchAgentError.cannotRemove(plist.path) }
            return true
        }
    }

    private var domain: String { "gui/\(userID)" }

    /// What `launchctl print` says about a service, or nil if that is unclear. 113 is "Could not find specified service".
    static func isLoaded(_ end: ProcessEnd) -> Bool? {
        switch end {
        case .exited(0): true
        case .exited(113): false
        default: nil
        }
    }

    private var service: String { "\(domain)/\(Self.label)" }

    /// The description of the loaded job, or nil if none is loaded.
    private func loadedJob() throws -> String? {
        let outcome = runner.run("/bin/launchctl", ["print", service], timeoutMs: 15_000, cancel: nil)
        guard let isLoaded = Self.isLoaded(outcome.end) else { throw LaunchAgentError.unclear }
        return isLoaded ? String(decoding: outcome.output, as: UTF8.self) : nil
    }

    static func runsOsrec(_ job: String) -> Bool {
        let lines = job.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let program = lines.first(where: { $0.hasPrefix("program = ") })?.dropFirst("program = ".count),
              (String(program) as NSString).lastPathComponent == "osrec", let arguments = lines.firstIndex(of: "arguments = {") else { return false }
        return lines[(arguments + 1)...].prefix(3) == [String(program), "run", "}"]
    }

    /// Returns false when nothing was loaded.
    @discardableResult private func stop() throws -> Bool {
        guard let job = try loadedJob() else { return false }
        guard Self.runsOsrec(job) else { throw LaunchAgentError.foreignJob(service: service) }
        let end = launchctl(["bootout", service])
        if end != .exited(0), try loadedJob() != nil { throw LaunchAgentError.launchctl(action: "bootout", status: end.status) }
        return true
    }

    private func launchctl(_ arguments: [String]) -> ProcessEnd {
        runner.run("/bin/launchctl", arguments, timeoutMs: 15_000, cancel: nil).end
    }
}

private extension ProcessEnd {
    var status: Int32? { if case .exited(let status) = self { status } else { nil } }
}
