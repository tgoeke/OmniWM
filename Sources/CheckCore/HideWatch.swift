import CoreGraphics

/// What the window list showed while `parktest` ran. Everything is measured here, and nothing taken from its output.
struct HideWatch {
    private struct Look {
        let time: Duration
        /// How many of the windows were hidden.
        let hidden: Int
        /// Those that were hidden. Others, such as small helpers, come and go by themselves.
        let areAllBack: Bool
    }

    /// In view before `parktest` started.
    private let before: [Int: Window]
    private var looks: [Look] = []
    /// The windows that were hidden when most of them were, at the same time.
    private(set) var hidden: Set<Int> = []

    init(before: [Window]) {
        self.before = Dictionary(before.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A window is hidden if it is on the parking display and no part of it is on a physical one.
    mutating func note(_ windows: [Window], physical: [CGRect], parking: CGRect?, at time: Duration) {
        // Displays that macOS does not list at this moment prove nothing.
        guard !physical.isEmpty else { return }
        var now: Set<Int> = []
        var back: Set<Int> = []
        for window in windows {
            guard let old = before[window.number], old.pid == window.pid, window.isOnScreen else { continue }
            if let parking, parking.intersects(window.frame), !physical.contains(where: { $0.intersects(window.frame) }) {
                now.insert(window.number)
            }
            if window.frame.isWithinOnePoint(of: old.frame) { back.insert(window.number) }
        }
        if now.count > hidden.count { hidden = now }
        looks.append(Look(time: time, hidden: now.count, areAllBack: back.isSuperset(of: hidden)))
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

    /// From the last look at which all were hidden, until all were back. Nil if that was not seen.
    var timeToReturn: Duration? {
        guard let full, let end = looks[full.last...].first(where: \.areAllBack) else { return nil }
        return end.time - looks[full.last].time
    }

    /// Whether they were hidden together for all of this time. Two looks can be some time apart, and the first and
    /// the last moment can fall between two of them.
    func stayedHidden(for time: Duration) -> Bool {
        guard let full else { return false }
        let near = looks[max(0, full.first - 1)...min(looks.count - 1, full.last + 1)]
        let gap = zip(near, near.dropFirst()).map { $1.time - $0.time }.max() ?? .zero
        return looks[full.first...full.last].allSatisfy { $0.hidden == hidden.count }
            && looks[full.last].time - looks[full.first].time + gap * 2 >= time
    }
}

extension CGRect {
    func isWithinOnePoint(of other: CGRect) -> Bool {
        abs(minX - other.minX) <= 1 && abs(minY - other.minY) <= 1 && abs(width - other.width) <= 1
            && abs(height - other.height) <= 1
    }
}
