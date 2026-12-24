import Dispatch
import Foundation
import Synchronization

/// Remembers that somebody asked the program to stop. The test looks at it between two steps.
public final class StopRequest: Sendable {
    private let flag = Atomic(false)

    public init() {}

    public var wasMade: Bool { flag.load(ordering: .acquiring) }

    /// True the first time.
    @discardableResult
    public func make() -> Bool { !flag.exchange(true, ordering: .acquiringAndReleasing) }

    /// Ctrl-C, an ordinary `kill`, a closed terminal window and Ctrl-\.
    public static let signals = [SIGINT, SIGTERM, SIGHUP, SIGQUIT]

    public func listen(
        to signals: [Int32] = StopRequest.signals, then notify: @escaping @Sendable () -> Void
    ) -> [any DispatchSourceSignal] {
        signals.map { number in
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global(qos: .userInitiated))
            source.setEventHandler { if self.make() { notify() } }
            source.resume()
            return source
        }
    }
}
