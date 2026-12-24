import CoreGraphics

/// What `parktest reopens` measured.
struct Reopening: Equatable, Sendable {
    struct Place: Equatable, Sendable {
        let frame: CGRect
        /// The display that shows most of the window. Nil if none does.
        let display: ConnectedDisplay?

        /// Displays are told apart by what macOS says about them, not by where they should be.
        init(_ frame: CGRect, on displays: [ConnectedDisplay]) {
            self.frame = frame
            display = displays.showingMost(of: frame)
        }
    }

    enum Quit: Equatable, Sendable {
        case notAsked, notHidden, asked, failed
        case finished(after: Duration)
    }

    /// The last place that was measured before the application was asked to quit.
    var hiddenAt: Place?
    var quit = Quit.notAsked
    /// Nil if the application did not say it.
    var foundPosition: Bool?

    // After it started again
    private(set) var first: Place?
    private(set) var latest: Place?
    /// Physical displays that showed a part of it.
    private(set) var seenOn: Set<String> = []
    /// Whether macOS listed the window before the application reported it.
    private(set) var wasSeenEarly = false
    private(set) var watched = Duration.zero
    private var firstSeen = Duration.zero

    mutating func note(_ frame: CGRect, on displays: [ConnectedDisplay], at now: Duration, isReported: Bool) {
        let place = Place(frame, on: displays)
        if first == nil {
            first = place
            firstSeen = now
            wasSeenEarly = !isReported
        }
        latest = place
        for display in displays.physical where display.frame.covers(frame) { seenOn.insert(display.name) }
        watched = now - firstSeen
    }
}

extension [ConnectedDisplay] {
    /// Nil if no display shows any part of the window.
    func showingMost(of window: CGRect) -> ConnectedDisplay? {
        self.max { $0.frame.sharedArea(with: window) < $1.frame.sharedArea(with: window) }
            .flatMap { $0.frame.covers(window) ? $0 : nil }
    }
}
