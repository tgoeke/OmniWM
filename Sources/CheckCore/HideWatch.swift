import CoreGraphics

/// What the window list showed while `parktest` ran. Everything is measured here, and nothing taken from its output.
struct HideWatch {
    private struct Look {
        let time: Duration
        /// How many of the wanted windows were hidden.
        let hidden: Int
        /// Those that were hidden and are not back.
        let away: Set<Int>
    }

    /// In view before `parktest` started.
    private let before: [Int: Window]
    /// The windows that `parktest` must hide. Others, such as small helpers, come and go by themselves.
    let wanted: Set<Int>
    private var looks: [Look] = []
    /// The wanted windows that were hidden when most of them were, at the same time.
    private(set) var hidden: Set<Int> = []
    /// How many windows were hidden at the last look.
    private(set) var hiddenNow = 0

    init(before: [Window], wanted: Set<Int>) {
        self.before = Dictionary(before.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        self.wanted = wanted
    }

    mutating func note(_ windows: [Window], physical: [CGRect], parking: CGRect?, at time: Duration) {
        // Displays that macOS does not list at this moment prove nothing.
        guard !physical.isEmpty else { return }
        var now: Set<Int> = []
        var back: Set<Int> = []
        for window in windows {
            guard let old = before[window.number], old.pid == window.pid, window.isOnScreen else { continue }
            if window.frame.isHidden(on: parking, physical) { now.insert(window.number) }
            if window.frame.isWithinOnePoint(of: old.frame) { back.insert(window.number) }
        }
        hiddenNow = now.count
        now.formIntersection(wanted)
        if now.count > hidden.count { hidden = now }
        looks.append(Look(time: time, hidden: now.count, away: back.isEmpty ? hidden : hidden.subtracting(back)))
    }

    /// The first and the last look at which all of `hidden` were hidden.
    private var full: (first: Int, last: Int)? {
        guard !hidden.isEmpty, let first = looks.firstIndex(where: { $0.hidden == hidden.count }),
            let last = looks.lastIndex(where: { $0.hidden == hidden.count })
        else { return nil }
        return (first, last)
    }

    /// From the last look before the first window was hidden, until the last one was. Nil if that was not seen.
    var timeToHide: Duration? {
        guard let full, let start = looks[..<full.first].lastIndex(where: { $0.hidden == 0 }) else { return nil }
        return looks[full.first].time - looks[start].time
    }

    /// From the last look at which all were hidden, until all were back but those that then
    /// moved themselves. Nil if that was not seen.
    func timeToReturn(without movedThemselves: Set<Int> = []) -> Duration? {
        guard let full, let end = looks[full.last...].first(where: { $0.away.isSubset(of: movedThemselves) }) else { return nil }
        return end.time - looks[full.last].time
    }

    /// Whether every look in between showed them hidden too.
    var stayedTogether: Bool {
        guard let full else { return false }
        return looks[full.first...full.last].allSatisfy { $0.hidden == hidden.count }
    }

    /// How long they were hidden together: at least from the first look that showed it to the last one, and at most
    /// from the look before the first one to the look after the last one.
    var timeHidden: ClosedRange<Duration> {
        guard let full else { return .zero ... .zero }
        let least = looks[full.last].time - looks[full.first].time
        let most = looks[min(looks.count - 1, full.last + 1)].time - looks[max(0, full.first - 1)].time
        return least...most
    }
}

extension CGRect {
    func isWithinOnePoint(of other: CGRect) -> Bool {
        abs(minX - other.minX) <= 1 && abs(minY - other.minY) <= 1 && abs(width - other.width) <= 1
            && abs(height - other.height) <= 1
    }

    /// On the parking display, with no part on a physical one.
    func isHidden(on parking: CGRect?, _ physical: [CGRect]) -> Bool {
        parking?.intersects(self) == true && !physical.contains { $0.intersects(self) }
    }
}
