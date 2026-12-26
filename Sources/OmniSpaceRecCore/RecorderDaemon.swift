import Darwin
import Foundation

public enum RecorderDaemonError: Error, CustomStringConvertible {
    case alreadyRunning
    public var description: String { "another osrec recorder is already running" }
}

/// Held by `run` for its whole life. The lock, not the file, shows that a recorder is running.
final class RecorderLock {
    private static let name = "recorder.lock"
    private let file: Journal.Descriptor

    init(directory: URL) throws {
        let folder = try Journal.openDirectory(directory, create: true)
        file = try Journal.openFile(Self.name, in: folder, flags: O_RDWR | O_CREAT)
        guard flock(file.raw, LOCK_EX | LOCK_NB) == 0 else { throw RecorderDaemonError.alreadyRunning }
        let text = Data("\(getpid())\n".utf8)
        ftruncate(file.raw, 0)
        _ = text.withUnsafeBytes { pwrite(file.raw, $0.baseAddress, $0.count, 0) }
    }

    /// Process ID of the running recorder (0 if it cannot be read), or nil when none is running.
    static func holder(directory: URL) -> Int32? {
        guard let folder = try? Journal.openDirectory(directory, create: false),
              let file = try? Journal.openFile(name, in: folder, flags: O_RDONLY) else { return nil }
        if flock(file.raw, LOCK_SH | LOCK_NB) == 0 {
            flock(file.raw, LOCK_UN)
            return nil
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        let count = max(0, pread(file.raw, &bytes, bytes.count, 0))
        return Int32(String(decoding: bytes.prefix(count), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }
}

/// `osrec run`: the recorder and the subscription on their own threads, and system notifications on the main one.
public enum RecorderDaemon {
    static let queryTimeoutMs = 2000

    @MainActor public static func run(directory: URL, locator: any OmniSpaceLocating = RunningAppLocator(), log: @escaping @Sendable (String) -> Void) throws -> Never {
        // With a replaced `osctl`, which tests use, this records no app that the old recorder could be recording too.
        if ProcessInfo.processInfo.environment["OSREC_OSCTL"]?.isEmpty ?? true {
            try LaunchAgent(folder: LaunchAgent.defaultFolder()).refuseBesideOldRecorder()
        }
        // Before the lock, because it refuses folders in which not even the lock file may be created.
        let journal = try Journal(directory: directory)
        let lock = try RecorderLock(directory: directory)
        let cancel = Cancellation()
        let inbox = RecorderInbox()
        let conditions = SessionConditions(tracksChanges: true, onChange: { inbox.post(.event) })
        conditions.observe()

        var signals: [any DispatchSourceSignal] = []
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { @Sendable in
                cancel.cancel()
                inbox.wake()
            }
            source.resume()
            signals.append(source)
        }

        let client = OmniSpaceClient(timeoutMs: queryTimeoutMs, cancel: cancel)
        Thread.detachNewThread {
            SubscriptionSupervisor(locator: locator, runner: ChildProcessRunner(), cancel: cancel, uptime: SystemClock.uptimeMs,
                                   sleep: cancel.wait(milliseconds:), log: log, post: inbox.post).run()
        }
        Thread.detachNewThread {
            let recorder = Recorder(
                clock: RecorderClock(),
                snapshots: Snapshotter(locator: locator, client: client, windowServer: CoreGraphicsSource(), conditions: conditions),
                journal: journal,
                facts: {
                    guard let location = locator.locate() else { return .init() }
                    return .init(bundleId: location.bundleId, version: try? client.version(location).get())
                },
                isStopping: { cancel.isCancelled }, log: log)
            recorder.start()
            while !cancel.isCancelled {
                autoreleasepool {
                    let due = recorder.nextDue
                    let wait = due == .min ? 0 : max(0, due - SystemClock.uptimeMs())
                    for input in inbox.take(waitingMs: wait) where !cancel.isCancelled { recorder.handle(input) }
                    recorder.tick()
                }
            }
            recorder.finish()
            exit(0)
        }
        // An idle port keeps the run loop from returning at once if nothing else is attached to it.
        RunLoop.main.add(Port(), forMode: .default)
        while true {
            withExtendedLifetime((lock, signals)) { _ = RunLoop.main.run(mode: .default, before: .distantFuture) }
        }
    }
}
