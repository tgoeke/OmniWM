import AppKit

public enum Processes {
    /// This process's parent, its parent, and so on.
    public static func ancestors(of pid: pid_t = getpid()) -> [pid_t] {
        var result: [pid_t] = [], current = pid
        while result.count < 64 {
            var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
            var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, current]
            guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { break }
            let parent = info.kp_eproc.e_ppid
            guard parent > 1, !result.contains(parent) else { break }
            result.append(parent)
            current = parent
        }
        return result
    }

    /// The application whose Accessibility permission applies, normally the terminal.
    public static func hostName() -> String {
        ancestors().lazy.compactMap { NSRunningApplication(processIdentifier: $0) }.first { $0.bundleIdentifier != nil }?.localizedName
            ?? "the terminal application that you are using"
    }

    public static var isOmniWMRunning: Bool {
        OmniWM.bundleIDs.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }

    public static var bootSession: String {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var value = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &value, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: value.prefix { $0 != 0 }, as: UTF8.self)
    }

    public static func permissionHelp(host: String) -> String {
        "Accessibility permission is missing. \(host) needs it: System Settings > Privacy & Security > Accessibility. "
            + "Turn it on there yourself, then quit and reopen \(host)."
    }
}
