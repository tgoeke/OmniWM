import Foundation
import OmniSpaceParkSettings

/// Decides when a test application must close itself.
public struct ClosingRule: Sendable {
    public let parent: pid_t
    public let limit: Duration

    public init(parent: pid_t, limit: Duration) {
        self.parent = parent
        self.limit = limit
    }

    /// macOS gives a process a new parent as soon as its parent ends, and never gives the
    /// old one back. The comparison is therefore safe even if the process number is reused.
    public func mustClose(currentParent: pid_t, elapsed: Duration) -> Bool {
        currentParent != parent || elapsed >= limit
    }
}

/// Watches from its own thread, so that a frozen main thread cannot stop it.
/// `close` must not wait for the main thread or for output to be read.
public func startWatchdog(
    _ rule: ClosingRule,
    pause: Duration,
    currentParent: @escaping @Sendable () -> pid_t = { getppid() },
    close: @escaping @Sendable () -> Void = { _exit(0) }
) {
    let start = ContinuousClock.now
    let thread = Thread {
        while !rule.mustClose(currentParent: currentParent(), elapsed: ContinuousClock.now - start) {
            Thread.sleep(forTimeInterval: pause.inSeconds)
        }
        close()
    }
    thread.qualityOfService = .userInitiated
    thread.start()
}

/// Freezes whatever runs on this thread. On the main thread, that is the whole application.
public func blockThisThread(for duration: Duration, pause: Duration) {
    let end = ContinuousClock.now + duration
    while ContinuousClock.now < end {
        Thread.sleep(forTimeInterval: pause.inSeconds)
    }
}
