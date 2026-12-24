import CoreGraphics

/// Collects what a test observed and answers the spec's four prototype questions. It never claims more than was seen.
public struct Findings: Sendable {
    public struct Window: Sendable {
        public var label: String
        public var original: CGRect
        /// Where it settled after parking. nil if it was never parked.
        public var parked: CGRect?
        public var isHeld = false
        public var wandered = false
        /// Where it was at the end. nil if it was closed, or if macOS gave no window list.
        public var final: CGRect?
        /// The final frame is within reach on a physical display.
        public var isFinalReachable = false
        /// The application stopped answering during a move, which may still happen later.
        public var isUncertain = false
        public var isBack: Bool { isFinalReachable && !isUncertain && (final.map { Geometry.isClose($0, original) } ?? false) }
        public init(label: String, original: CGRect) { (self.label, self.original) = (label, original) }
    }

    public var windows: [Window] = []
    public var watchedSeconds = 0
    public var sleeps = 0
    public var parkingLost = false
    public var displayChanges: [String] = []
    /// The physical displays differ from the start, now that the test is over. nil if not checked.
    public var displaysDifferAtEnd: Bool?
    /// False if macOS gave no window list at the end, so that a missing window is not mistaken for a closed one.
    public var isWindowListKnown = true

    public init() {}

    public var windowsReturned: Bool { windows.allSatisfy(\.isBack) }

    /// Every question has a good answer: each window was parked, stayed and came back, and no display changed or was lost.
    public var isGood: Bool {
        !windows.isEmpty && watchedSeconds > 0 && windows.allSatisfy { $0.parked != nil && $0.isHeld && !$0.wandered && $0.isBack }
            && !parkingLost && displaysDifferAtEnd == false
    }

    /// The saved positions are no longer needed: every window is back or was closed.
    public var canForgetPositions: Bool { isWindowListKnown && windows.allSatisfy { $0.final == nil || $0.isBack } }

    public var lines: [String] { ["RESULTS", stayed, returned, killed, displays] }

    private var stayed: String {
        let parked = windows.filter { $0.parked != nil }
        guard !parked.isEmpty, watchedSeconds > 0 else { return "1. Do windows stay where they are put? Not tested." }
        let bad = parked.filter { !$0.isHeld || $0.wandered }.map(\.label)
        let sleep = sleeps == 0 ? "Sleep and wake was not tested." : "The Mac slept \(sleeps) time(s) during this."
        let lost = parkingLost ? " macOS dropped the parking display at least once." : ""
        let answer = bad.isEmpty ? yes(parked.count) : "No. These did not stay: \(bad.joined(separator: ", "))"
        return "1. Do windows stay where they are put? \(answer), over \(watchedSeconds) seconds.\(notTested) \(sleep)\(lost)"
    }

    private var returned: String {
        let question = "2. Do windows return at the correct size and position?"
        let parked = windows.filter { $0.parked != nil }
        guard !parked.isEmpty else { return "\(question) Not tested." }
        let problems = parked.compactMap { w -> String? in
            guard let final = w.final else {
                return "\(w.label): \(isWindowListKnown ? "not found at the end" : "not known, because macOS gave no window list")"
            }
            if w.isUncertain { return "\(w.label): not confirmed, because the application stopped answering" }
            if !w.isFinalReachable { return "\(w.label): out of reach at \(Geometry.describe(final))" }
            guard !w.isBack else { return nil }
            return "\(w.label): was \(Geometry.describe(w.original)), now \(Geometry.describe(final))"
        }
        let resized = parked.filter { w in w.parked.map { !Geometry.isClose($0.size, w.original.size) } ?? false }.map(\.label)
        let note = resized.isEmpty ? "" : " Changed size while parked: \(resized.joined(separator: ", "))."
        return "\(question) \(problems.isEmpty ? "\(yes(parked.count))." : "No. \(problems.joined(separator: "; ")).")\(notTested)\(note)"
    }

    private func yes(_ count: Int) -> String { count == windows.count ? "Yes, all \(count)" : "Yes for \(count) of \(windows.count)" }

    private var notTested: String {
        let missing = windows.filter { $0.parked == nil }.map(\.label)
        return missing.isEmpty ? "" : " Not tested, because parking could not be confirmed: \(missing.joined(separator: ", "))."
    }

    private var killed: String {
        "3. Where do windows go when the tool is killed? Not seen in this run. "
            + "\"parktest restore\" records it after a kill -9 (see README)."
    }

    private var displays: String {
        let during = displayChanges.isEmpty ? "" : " Changes seen during the test: \(displayChanges.joined(separator: "; "))."
        let answer = switch displaysDifferAtEnd {
        case nil: "Not checked at the end."
        case true?: "No. They are different now."
        case false?: displayChanges.isEmpty ? "Yes." : "They are back where they started, but did not stay put throughout."
        }
        return "4. Do the physical displays stay exactly where they were? \(answer)\(during)"
    }
}
