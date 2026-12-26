import Darwin
import OmniSpaceParkCore

/// When the Mac and a process started.
enum Starts {
    /// macOS makes a new one at each start. The start time would change with the clock.
    static let mac: String? = {
        var code = [UInt8](repeating: 0, count: 64)
        var size = code.count
        guard sysctlbyname("kern.bootsessionuuid", &code, &size, nil, 0) == 0 else { return nil }
        let text = String(decoding: code.prefix(size).prefix { $0 != 0 }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }()

    /// In microseconds since 1970, as macOS noted it then. Nil if there is no such process.
    static func process(_ pid: Int32) throws(NoAnswer) -> Int? {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, UInt32(query.count), &process, &size, nil, 0) == 0 else { throw NoAnswer() }
        guard size > 0 else { return nil }
        let start = process.kp_proc.p_un.__p_starttime
        return Int(start.tv_sec) * 1_000_000 + Int(start.tv_usec)
    }
}
