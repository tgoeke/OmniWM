import Dispatch
import Foundation
import OmniSpaceParkCore
import Synchronization

/// Writes one log. `write` waits for nothing. What it was given is in the hands of macOS when `catchUp` returns, so
/// `kill -9` loses none of that. But a disk that is slow or does not answer must not hold up a rescue: once the time
/// for that is used up, `catchUp` waits no more, and the rest is written as fast as the disk allows. A `kill -9`
/// then loses what was not written yet.
public final class LogFile: LogWriter {
    /// The same as `write` of macOS, which the tests replace.
    typealias Write = @Sendable (Int32, UnsafeRawPointer?, Int) -> Int

    private struct State: Sendable {
        var file: Int32?
        /// Whether at least a part of the log exists.
        var hasText = false
        var hasFailed = false
        /// Texts that were not written yet.
        var waiting = 0
        /// How long `catchUp` may still wait in all.
        var patience: Duration
    }

    private let folder: LogFolder
    private let name: String
    private let patience: Duration
    private let writeBytes: Write
    private let state: Mutex<State>
    /// Every step on the disk is done here, one after the other.
    private let queue = DispatchQueue(label: "works.summitcode.omnispacewm.ospark.log", qos: .userInitiated)

    var path: String { folder.path + "/" + name }

    public convenience init(tool: String, patience: Duration) {
        self.init(tool: tool, patience: patience, in: .standard, date: Date(), pid: getpid(), write: Darwin.write)
    }

    init(tool: String, patience: Duration, in folder: LogFolder, date: Date, pid: Int32, write: @escaping Write) {
        self.folder = folder
        self.patience = patience
        name = LogFolder.name(tool: tool, date: date, pid: pid)
        writeBytes = write
        state = Mutex(State(patience: patience))
        queue.async { self.open() }
    }

    public func write(_ text: String) {
        state.withLock { $0.waiting += 1 }
        queue.async {
            self.append(text)
            self.state.withLock { $0.waiting -= 1 }
        }
    }

    public func catchUp() {
        let rest = state.withLock { $0.patience }
        guard rest > .zero else { return }
        let start = ContinuousClock.now
        waitForQueue(rest)
        let time = ContinuousClock.now - start
        state.withLock { $0.patience -= time }
    }

    private func waitForQueue(_ longest: Duration) {
        let isDone = DispatchSemaphore(value: 0)
        queue.async { isDone.signal() }
        _ = isDone.wait(timeout: .now() + longest.inSeconds)
    }

    public func close() -> String? {
        // The program ends soon, so the last lines get some time of their own.
        waitForQueue(patience)
        return state.withLock { state in
            guard state.hasFailed || state.waiting > 0 else { return nil }
            return state.hasText
                ? "The log of this run is not complete: \(path)" : "There is no log of this run, because it could not be written in \(folder.path)"
        }
    }

    // MARK: On the queue

    private func open() {
        guard let folder = folder.openForWriting() else {
            state.withLock { $0.hasFailed = true }
            return
        }
        defer { Darwin.close(folder) }
        let file = openat(folder, name, O_WRONLY | O_CREAT | O_EXCL | O_APPEND | O_NOFOLLOW | O_CLOEXEC, 0o600)
        state.withLock { state in
            if file >= 0 { state.file = file } else { state.hasFailed = true }
        }
        LogFolder.deleteOldLogs(in: folder, except: name)
    }

    private func append(_ text: String) {
        guard let file = state.withLock({ $0.hasFailed ? nil : $0.file }) else { return }
        var rest = Array(text.utf8)[...]
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { writeBytes(file, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else {
                // A log with a gap would say something wrong, so nothing more is written.
                let isEmpty = state.withLock { state in
                    state.hasFailed = true
                    return !state.hasText
                }
                if isEmpty { unlink(path) }
                return
            }
            state.withLock { $0.hasText = true }
            rest = rest.dropFirst(count)
        }
    }
}
