import Foundation

/// Delay between connection attempts: 1, 2, 4, 8, 16, then 30 seconds.
struct Backoff {
    static let maximumMs = 30_000
    private var nextMs = 1000

    /// A connection that lasted is evidence of health, so only then does the delay start over. A connection that drops
    /// at once keeps backing off.
    mutating func delay(after failure: OmniSpaceFailure, connectedForMs: Int64?) -> Int {
        if failure == .invalidArguments { return Self.maximumMs }
        if let connectedForMs, connectedForMs >= Int64(Self.maximumMs) { nextMs = 1000 }
        defer { nextMs = min(nextMs * 2, Self.maximumMs) }
        return nextMs
    }
}

/// Keeps one `osctl subscribe` running. Blocks its thread until cancelled.
public final class SubscriptionSupervisor {
    static let startTimeoutMs = 10_000

    private let locator: any OmniSpaceLocating
    private let runner: any ProcessRunning
    private let cancel: Cancellation
    private let uptime: () -> Int64
    private let sleep: (Int) -> Void
    private let log: (String) -> Void
    private let post: (RecorderInput) -> Void
    private var backoff = Backoff()

    public init(locator: any OmniSpaceLocating, runner: any ProcessRunning, cancel: Cancellation, uptime: @escaping () -> Int64,
                sleep: @escaping (Int) -> Void, log: @escaping (String) -> Void, post: @escaping (RecorderInput) -> Void) {
        (self.locator, self.runner, self.cancel, self.uptime) = (locator, runner, cancel, uptime)
        (self.sleep, self.log, self.post) = (sleep, log, post)
    }

    public func run() {
        while !cancel.isCancelled {
            let (failure, connectedFor) = autoreleasepool { connectOnce() }
            if cancel.isCancelled { return }
            if failure == .invalidArguments { log("osctl rejected the subscription arguments; this is a bug in osrec") }
            post(.disconnected(failure))
            sleep(backoff.delay(after: failure, connectedForMs: connectedFor))
        }
    }

    private func connectOnce() -> (OmniSpaceFailure, Int64?) {
        guard let location = locator.locate() else { return (.notRunning, nil) }
        var lines = LineSplitter()
        var connectedAt: Int64?
        var code: String?
        let end = runner.stream(location.cliPath, OmniSpaceClient.subscription, passesSocket: location.isBundled, startTimeoutMs: Self.startTimeoutMs, cancel: cancel) { chunk in
            lines.add(chunk) { line in
                // Only the header is decoded; the payload can contain titles and is dropped here.
                let header = line.flatMap(Decoding.header)
                if header?.ok == false { code = header?.code }
                if connectedAt == nil, header?.ok == true, header?.kind == "subscribe" || header?.kind == "event" {
                    connectedAt = uptime()
                    post(.connected)
                }
                // A line that cannot be read is still a hint; the reply and the final error are not.
                if connectedAt != nil, header?.kind != "subscribe", header?.ok != false { post(.event) }
            }
            return connectedAt != nil
        }
        return (OmniSpaceFailure.from(end, code: code) ?? .streamEnded, connectedAt.map { uptime() - $0 })
    }
}
