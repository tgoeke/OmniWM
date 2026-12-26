import Darwin
import Foundation

/// The recorder before it was renamed. It and this one must never run at once, so `install` and `run` look for it.
/// They change nothing about it, and never touch its recordings. Its name appears in this file only.
enum OldRecorder {
    static let label = "com.summitcodeworks.omnirec"
    static let programName = label.split(separator: ".").last.map(String.init) ?? label

    /// Fails if the old login item has a file or is loaded. `launchctl` runs that command and returns how it ended.
    static func refuseIfInstalled(folder: URL, domain: String, launchctl: ([String]) -> ProcessEnd) throws {
        let service = "\(domain)/\(label)", plist = folder.appendingPathComponent(label + ".plist")
        let isLoaded: Bool
        switch launchctl(["print", service]) {
        case .exited(0): isLoaded = true
        case .exited(113): isLoaded = false // "Could not find specified service"
        default: throw OldRecorderError.unclear("launchctl")
        }
        let bootout = "launchctl bootout \(service)"
        guard LaunchAgent.exists(plist) else {
            if isLoaded { throw OldRecorderError.installed(removal: bootout) }
            return
        }
        guard let program = LaunchAgent.program(in: plist, label: label, name: programName) else {
            throw OldRecorderError.unknownFile(plist.path, stop: isLoaded ? bootout : nil)
        }
        if FileManager.default.isExecutableFile(atPath: program) { throw OldRecorderError.installed(removal: "\(quoted(program)) uninstall") }
        throw OldRecorderError.installed(removal: (isLoaded ? bootout + " && " : "") + "rm \(quoted(plist.path))")
    }

    /// Fails if this user runs the old program, however it was started.
    static func refuseIfRunning(name: String = programName) throws {
        guard let processes = processes() else { throw OldRecorderError.unclear("macOS") }
        if let pid = processes.first(where: { $0.name == name })?.pid { throw OldRecorderError.running(pid) }
    }

    /// This user's processes, or nil if macOS does not list them.
    static func processes() -> [(pid: pid_t, name: String)]? {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        var size = 0
        guard sysctl(&query, 4, nil, &size, nil, 0) == 0 else { return nil }
        // Processes can start between the two calls.
        size *= 2
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        size = list.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, 4, &list, &size, nil, 0) == 0, size > 0 else { return nil }
        return list.prefix(size / MemoryLayout<kinfo_proc>.stride).map { process in
            (process.kp_proc.p_pid, withUnsafeBytes(of: process.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) })
        }
    }

    private static func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

public enum OldRecorderError: Error, Equatable, CustomStringConvertible {
    case installed(removal: String)
    case unknownFile(String, stop: String?)
    case running(pid_t)
    case unclear(String)

    public var description: String {
        switch self {
        case .installed(let removal): """
            the recorder is still installed under its old name, and two recorders must not run at once. Nothing was installed.
            Remove the old one with:

              \(removal)

            Its recordings are kept. Then run 'osrec install' again.
            """
        case .unknownFile(let path, let stop): """
            there is a file in the place of the old recorder's login item, but the old recorder did not write it. Nothing was installed.
            Look at this file, and move it to another folder:

              \(path)

            """ + (stop.map { "The login item is also loaded. Stop it with:\n\n  \($0)\n\n" } ?? "") + "Then run 'osrec install' again."
        case .running(let pid): """
            the recorder is already running under its old name (process \(pid)), and two recorders must not run at once.
            If you started it in a terminal, press Control-C there. If it starts at login, 'osrec install' shows how to remove it.
            """
        case .unclear(let source): "cannot tell whether the old recorder is installed or running, because \(source) gave no clear answer. Nothing was started. Try again"
        }
    }
}
