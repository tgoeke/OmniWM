import Foundation
import Synchronization

public enum OmniSpaceRec {
    public static let version = "0.1.0"
}

public enum SystemClock {
    /// Unix milliseconds. Used in records, never for intervals.
    @Sendable public static func wallMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    /// Monotonic milliseconds that keep counting during system sleep. Used for all intervals.
    @Sendable public static func uptimeMs() -> Int64 { Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1_000_000) }
}

public struct RecorderClock: Sendable {
    var wall: @Sendable () -> Int64
    var uptime: @Sendable () -> Int64
    public init(wall: @escaping @Sendable () -> Int64 = SystemClock.wallMs, uptime: @escaping @Sendable () -> Int64 = SystemClock.uptimeMs) {
        (self.wall, self.uptime) = (wall, uptime)
    }
}

public enum RecorderInput: Equatable, Sendable {
    /// Something in OmniSpaceWM or the session changed. Only a hint: it carries no content.
    case event
    case connected
    case disconnected(OmniSpaceFailure)
}

public protocol JournalAppending: Sendable {
    func append(_ records: [Record]) throws -> AppendResult
}
extension Journal: JournalAppending {}

/// Hands inputs from the subscription thread to the recorder thread.
final class RecorderInbox: Sendable {
    private let pending = Mutex<[RecorderInput]>([])
    private let signal = DispatchSemaphore(value: 0)

    func post(_ input: RecorderInput) {
        pending.withLock { if input != .event || $0.last != .event { $0.append(input) } }
        signal.signal()
    }

    func wake() { signal.signal() }

    func take(waitingMs: Int64) -> [RecorderInput] {
        if waitingMs > 0 { _ = signal.wait(timeout: .now() + .milliseconds(Int(waitingMs))) }
        while signal.wait(timeout: .now()) == .success {}
        return pending.withLock { items in
            defer { items = [] }
            return items
        }
    }
}
