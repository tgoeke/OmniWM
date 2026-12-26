import Darwin
import Foundation
import Synchronization

/// A one-way switch that wakes blocked waits. It is a pipe, so `poll` can wait for it together with a child's output.
public final class Cancellation: Sendable {
    private let readEnd: Int32
    private let writeEnd: Int32
    private let flag = Mutex(false)

    public init() {
        var ends: [Int32] = [-1, -1]
        precondition(pipe(&ends) == 0, "cannot create a pipe")
        (readEnd, writeEnd) = (ends[0], ends[1])
        _ = fcntl(readEnd, F_SETFD, FD_CLOEXEC)
        _ = fcntl(writeEnd, F_SETFD, FD_CLOEXEC)
    }

    deinit {
        close(readEnd)
        close(writeEnd)
    }

    public var isCancelled: Bool { flag.withLock { $0 } }

    public func cancel() {
        flag.withLock {
            guard !$0 else { return }
            $0 = true
            var byte: UInt8 = 1
            _ = write(writeEnd, &byte, 1)
        }
    }

    /// Sleeps for at most `milliseconds`. Returns early when cancelled.
    public func wait(milliseconds: Int) {
        let deadline = SystemClock.uptimeMs() + Int64(milliseconds)
        while !isCancelled {
            let left = deadline - SystemClock.uptimeMs()
            guard left > 0 else { return }
            var item = descriptor
            _ = poll(&item, 1, Int32(clamping: left))
        }
    }

    fileprivate var descriptor: pollfd { pollfd(fd: readEnd, events: Int16(POLLIN), revents: 0) }
}

public enum ProcessEnd: Equatable, Sendable {
    case exited(Int32)
    case signaled
    case timedOut
    case cancelled
    case outputTooLarge
    case failedToStart
}

public struct ProcessOutcome: Sendable {
    public var end: ProcessEnd
    public var output: Data
    public init(end: ProcessEnd, output: Data = Data()) { (self.end, self.output) = (end, output) }
}

public protocol ProcessRunning: Sendable {
    /// Runs to completion and collects standard output.
    /// The child gets `OMNIWM_SOCKET` only with `passesSocket`.
    func run(_ path: String, _ arguments: [String], passesSocket: Bool, timeoutMs: Int, cancel: Cancellation?) -> ProcessOutcome
    /// Runs until the child exits. `onOutput` returns true once the child has proved it is working; until then
    /// `startTimeoutMs` applies, and afterwards only cancellation ends it early.
    func stream(_ path: String, _ arguments: [String], passesSocket: Bool, startTimeoutMs: Int, cancel: Cancellation, onOutput: (Data) -> Bool) -> ProcessEnd
}

extension ProcessRunning {
    func run(_ path: String, _ arguments: [String], timeoutMs: Int, cancel: Cancellation?) -> ProcessOutcome {
        run(path, arguments, passesSocket: false, timeoutMs: timeoutMs, cancel: cancel)
    }
}

/// Starts children with `posix_spawn` and drains their output on the calling thread, so output of any size cannot fill
/// the pipe and block the child. Standard error is discarded unread: it can contain text osrec must not keep.
public struct ChildProcessRunner: ProcessRunning {
    static let maxOutput = 32 * 1024 * 1024
    public init() {}

    public func run(_ path: String, _ arguments: [String], passesSocket: Bool, timeoutMs: Int, cancel: Cancellation?) -> ProcessOutcome {
        let deadline = SystemClock.uptimeMs() + Int64(timeoutMs)
        var output = Data()
        let end = execute(path, arguments, passesSocket, cancel: cancel, deadline: { deadline }) { chunk in
            output.append(contentsOf: chunk)
            return output.count <= Self.maxOutput
        }
        return ProcessOutcome(end: end, output: output)
    }

    public func stream(_ path: String, _ arguments: [String], passesSocket: Bool, startTimeoutMs: Int, cancel: Cancellation, onOutput: (Data) -> Bool) -> ProcessEnd {
        var deadline: Int64? = SystemClock.uptimeMs() + Int64(startTimeoutMs)
        return execute(path, arguments, passesSocket, cancel: cancel, deadline: { deadline }) { chunk in
            if onOutput(Data(chunk)) { deadline = nil }
            return true
        }
    }

    private func execute(_ path: String, _ arguments: [String], _ passesSocket: Bool, cancel: Cancellation?, deadline: () -> Int64?,
                         onChunk: (UnsafeRawBufferPointer) -> Bool) -> ProcessEnd {
        guard let child = Self.spawn(path, arguments, passesSocket) else { return .failedToStart }
        defer { close(child.output) }
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            if cancel?.isCancelled == true { return Self.kill(child.pid, .cancelled) }
            var wait: Int32 = -1
            if let limit = deadline() {
                let left = limit - SystemClock.uptimeMs()
                guard left > 0 else { return Self.kill(child.pid, .timedOut) }
                wait = Int32(clamping: left)
            }
            var items = [pollfd(fd: child.output, events: Int16(POLLIN), revents: 0)]
            if let cancel { items.append(cancel.descriptor) }
            guard poll(&items, nfds_t(items.count), wait) > 0, items[0].revents != 0 else { continue }
            let count = read(child.output, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            let accepted = buffer.withUnsafeBytes { onChunk(UnsafeRawBufferPointer(rebasing: $0[..<count])) }
            if !accepted { return Self.kill(child.pid, .outputTooLarge) }
        }
        // Output is closed. The child should be gone, but one that lingers must not hold us.
        let limit = min(deadline() ?? .max, SystemClock.uptimeMs() + 2000)
        while true {
            var status: Int32 = 0
            let result = waitpid(child.pid, &status, WNOHANG)
            if result == child.pid { return status & 0x7F == 0 ? .exited((status >> 8) & 0xFF) : .signaled }
            if result < 0, errno != EINTR { return .signaled }
            if cancel?.isCancelled == true { return Self.kill(child.pid, .cancelled) }
            if SystemClock.uptimeMs() >= limit { return Self.kill(child.pid, .timedOut) }
            usleep(1000)
        }
    }

    /// Kills the child's whole process group, then reaps the child without ever waiting long for it.
    private static func kill(_ pid: pid_t, _ end: ProcessEnd) -> ProcessEnd {
        _ = Darwin.kill(-pid, SIGKILL)
        _ = Darwin.kill(pid, SIGKILL)
        for _ in 0..<100 {
            if waitpid(pid, nil, WNOHANG) != 0 { return end }
            usleep(1000)
        }
        Thread.detachNewThread { while waitpid(pid, nil, 0) < 0, errno == EINTR {} }
        return end
    }

    private static func spawn(_ path: String, _ arguments: [String], _ passesSocket: Bool) -> (pid: pid_t, output: Int32)? {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return nil }
        defer { close(ends[1]) }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, ends[1], 1)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var defaults = sigset_t(), mask = sigset_t()
        sigfillset(&defaults)
        sigemptyset(&mask)
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        posix_spawnattr_setsigmask(&attributes, &mask)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(
            POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

        var argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) }
        argv.append(nil)
        defer { argv.forEach { free($0) } }
        var environment = ProcessInfo.processInfo.environment.filter { passesSocket || $0.key != "OMNIWM_SOCKET" }.map { strdup("\($0.key)=\($0.value)") }
        environment.append(nil)
        defer { environment.forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, path, &actions, &attributes, argv, environment) == 0 else {
            close(ends[0])
            return nil
        }
        return (pid, ends[0])
    }
}

/// Splits a byte stream into lines. A line over the limit is reported as nil and dropped, so memory stays bounded.
struct LineSplitter {
    var limit = 8 * 1024 * 1024
    private var buffer = Data()
    private var skipping = false

    init(limit: Int = 8 * 1024 * 1024) { self.limit = limit }

    mutating func add(_ chunk: Data, onLine: (Data?) -> Void) {
        var rest = chunk[...]
        while let newline = rest.firstIndex(of: 0x0A) {
            if skipping {
                skipping = false
                onLine(nil)
            } else {
                buffer.append(rest[..<newline])
                onLine(buffer.count > limit ? nil : buffer)
            }
            buffer = Data()
            rest = rest[(newline + 1)...]
        }
        guard !skipping else { return }
        buffer.append(rest)
        if buffer.count > limit {
            skipping = true
            buffer = Data()
        }
    }
}
