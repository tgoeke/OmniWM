import CoreGraphics

/// Finds the known rare cases, which docs/parktest-logs.md describes, among the events of a run of `parktest`. It
/// shares nothing with the code that moves windows, so a mistake there is not repeated here.
struct KnownCases: Sendable {
    private struct Request: Sendable {
        let start: Duration
        let change: RunRequest
    }

    /// Something after which `parktest` cannot know any more that the owner moved a window.
    private struct Trouble: Sendable {
        /// Follows "shortly before".
        let text: String
        /// How long after the click or key press.
        let delay: Duration
        /// Where the window was seen after it had moved.
        var seen: CGRect?

        static let minimized = "it was minimized or hidden"
    }

    private struct History: Sendable {
        let window: LoggedWindow
        /// Where it belongs. Nil until the windows return.
        var wanted: CGRect?
        /// Where it was hidden.
        var hidden: CGPoint?
        /// When it was last seen where it belongs, since the last request.
        var settled: (time: Duration, place: CGRect)?
        /// The first click or key press since then.
        var input: Duration?
        var trouble: Trouble?
        /// The same, once it was asked to go back although it was seen somewhere else.
        var undone: Trouble?
        /// It was seen somewhere else, and nobody had asked for that.
        var moved: (time: Duration, place: CGRect)?
        /// The last request to return it.
        var request: Request?
        /// The last two of them.
        var pair: (first: Duration, second: Duration)?
        var reported: Duration?
        /// The size that its application was asked for.
        var sizeAsked: CGSize?
        /// Its size after that, if it is too small.
        var small: CGSize?
        /// Its application did not answer the last request to return it, or a question about it.
        var isStuck = false
        var isUnreadable = false
        var isSilent: Bool { isStuck || isUnreadable }
        var end: WindowEnd?
        /// It was left alone because it kept moving itself, whatever was clicked.
        var isGivenUp = false

        mutating func forgetPlace() { (settled, input, trouble, moved) = (nil, nil, nil, nil) }

        /// Only for a window that was back, and that somebody can have dragged since then.
        mutating func note(_ text: String, at time: Duration, _ lastInput: Duration?) {
            guard trouble == nil, settled != nil, let input, input <= time else { return }
            let latest = lastInput.flatMap { $0 <= time ? $0 : nil } ?? input
            trouble = Trouble(text: text, delay: time - latest, seen: moved?.place)
        }
    }

    /// If one look at all windows takes longer than this, it is slow.
    let slowLook: Duration
    /// The process of this program. Its own windows do not move by themselves.
    let ownPid: Int32
    private var histories: [Int: History] = [:]
    /// Two requests for one window since the last look at the displays.
    private var pairs: [(window: Int, first: Duration, second: Duration)] = []
    private var lastInput: Duration?
    private var lastSpace: Duration?
    /// Every move of a display, with the place that it had before.
    private var shifts: [(before: CGRect, after: CGRect)] = []
    private var answering: [Int32: Bool] = [:]
    private var lookStart: Duration?
    /// In the whole run, which can watch more than once.
    private var longestLook = Duration.zero
    private var looked = 0
    /// Each case only once for each window.
    private var named: Set<[Int]> = []

    init(slowLook: Duration, ownPid: Int32) {
        self.slowLook = slowLook
        self.ownPid = ownPid
    }

    var isAnyNamed: Bool { !named.isEmpty }

    /// Gives a line for each case that this event shows.
    mutating func note(_ event: RunEvent, at time: Duration) -> [String] {
        switch event {
        case .said, .stopRequested, .displaysDiffer: return []
        case .wanted(let window, let place): change(window) { $0.wanted = place }
        case .asked(let window, let change, _): return asked(window, change, at: time)
        case .answered(let window, _, let isAnswered):
            if isAnswered, let pid = window.pid { answering[pid] = true }
            change(window) {
                guard $0.request != nil else { return }
                $0.isStuck = !isAnswered
                if !isAnswered { $0.sizeAsked = nil }
            }
        case .notReported(let window): change(window) { $0.isUnreadable = true }
        case .answers(let pid, let answers): answering[pid] = answers
        case .place(let window, let place?): return saw(window, at: place, time)
        case .place(let window, nil):
            let input = lastInput
            change(window) { $0.note(Trouble.minimized, at: time, input) }
        case .reported(let window, let place, let isShown):
            change(window) { ($0.reported, $0.isUnreadable) = (time, false) }
            // macOS gives no place for a minimized window, but its application does.
            if !isShown { return saw(window, at: place, time) }
        case .input:
            lastInput = time
            for id in histories.keys {
                guard let settled = histories[id]?.settled, histories[id]?.input == nil, time >= settled.time else { continue }
                histories[id]?.input = time
            }
        case .sleep(let duration): noteTrouble("the Mac slept", at: time, isOver: duration != nil)
        case .displaysNotListed: noteTrouble("macOS did not list the displays", at: time, isOver: true)
        case .displays(let now, let before, let earliest): return displaysChanged(from: before, to: now, at: time, earliest)
        case .lookedAtDisplays: pairs = []
        case .space(let earliest): return spaceChanged(at: time, earliest)
        case .lookBegan: lookStart = time
        case .lookEnded(let windows):
            guard let start = lookStart else { return [] }
            if time - start > longestLook { (longestLook, looked) = (time - start, windows) }
            lookStart = nil
        case .watchEnded: lookStart = nil
        case .gaveUp(let window, _): change(window) { $0.isGivenUp = true }
        case .ended(let window, let end): change(window) { $0.end = end }
        }
        return []
    }

    /// The cases that only the end of a run shows.
    mutating func finish() -> [String] {
        var lines: [String] = []
        let all = histories.values.sorted { $0.window.id < $1.window.id }
        let left = all.filter { if case .notBack = $0.end { true } else { false } }
        for (pid, windows) in Dictionary(grouping: left, by: \.window.pid).sorted(by: { $0.key ?? 0 < $1.key ?? 0 }) {
            // One that was asked and answered was not forgotten. It refused.
            let stuck = windows.filter(\.isSilent)
            let healthy = windows.filter { !$0.isSilent && $0.request == nil }
            guard let pid, answering[pid] == true, !stuck.isEmpty, !healthy.isEmpty else { continue }
            func numbers(_ windows: [History]) -> String {
                (windows.count == 1 ? "window " : "windows ")
                    + windows.map { $0.window.number.map(String.init) ?? "?" }.joined(separator: ", ")
            }
            lines += name(
                1, isCertain: false, "\(stuck[0].window.oneLineName) did not answer for \(numbers(stuck)), and there was no "
                    + "time to ask for \(numbers(healthy)), which may not be stuck. Run parktest restore",
                for: stuck[0].window)
        }
        for history in left where history.window.pid != ownPid && !history.isGivenUp {
            guard let settled = history.settled, let moved = history.moved, let input = history.input,
                input <= moved.time + .clockTolerance
            else { continue }
            lines += name(
                2, isCertain: false, "\(history.window.label), was back, and then moved from \(settled.place.logText) to "
                    + "\(moved.place.logText) at about the time of a click or a key press. So it was left there. If you did "
                    + "not move it, its application or macOS did", for: history.window)
        }
        for history in all {
            if let undone = history.undone {
                lines += nameUndone(undone, "then asked to go back, but was not seen there", for: history.window)
            }
            lines += nameSmall(history)
        }
        if longestLook > slowLook {
            lines += name(6, "the watch for late moves was slow. The longest look at all \(looked) windows took \(longestLook.logText)")
        }
        return lines
    }

    // MARK: Requests

    private mutating func asked(_ window: LoggedWindow, _ change: RunRequest, at time: Duration) -> [String] {
        var history = histories[window.id] ?? History(window: window)
        defer { histories[window.id] = history }
        let isReturn = switch change {
        case .position(let point): history.wanted.map { point.isClose(to: $0.origin) } ?? false
        case .size: history.request != nil
        }
        guard isReturn else {
            if case .position(let point) = change { history.hidden = point }
            history.forgetPlace()
            (history.request, history.pair, history.sizeAsked, history.small, history.undone) = (nil, nil, nil, nil, nil)
            return []
        }

        if let trouble = history.trouble, trouble.seen != nil { history.undone = trouble }
        var lines = nameSmall(history)
        if history.small != nil { (history.sizeAsked, history.small) = (nil, nil) }
        if case .size(let size) = change {
            // On the way to its own size, it can be asked for another one first.
            history.sizeAsked = history.wanted.map { size.isWithinOnePoint(of: $0.size) } == true ? size : nil
        }

        if let earlier = history.request, earlier.change.hasSameGoal(as: change) {
            history.pair = (earlier.start, time)
            pairs.append((window.id, earlier.start, time))
            // If its application has reported it since, it is on a Space in view.
            if let lastSpace, lastSpace > earlier.start, history.reported ?? .zero < lastSpace {
                lines += nameSpace(window)
            }
        }
        history.request = Request(start: time, change: change)
        history.isGivenUp = false
        history.forgetPlace()
        return lines
    }

    private mutating func nameUndone(_ trouble: Trouble, _ end: String, for window: LoggedWindow) -> [String] {
        guard let seen = trouble.seen else { return [] }
        return name(
            3, isCertain: false, "\(window.label), moved to \(seen.logText) shortly before \(trouble.text), "
                + "\(trouble.delay.logText) after a click or a key press, and was \(end). You may have dragged it there",
            for: window)
    }

    private mutating func nameSmall(_ history: History) -> [String] {
        guard let size = history.sizeAsked, let small = history.small else { return [] }
        return name(
            5, "\(history.window.label), came back too small and did not take its size at the first request. It was "
                + "\(small.text) and not \(size.text)", for: history.window)
    }

    // MARK: Places

    private mutating func saw(_ window: LoggedWindow, at place: CGRect, _ time: Duration) -> [String] {
        let shifts = shifts
        var undone: Trouble?
        change(window) { history in
            if let size = history.sizeAsked {
                let isSmall = size.width - place.width > 1 || size.height - place.height > 1
                history.small = isSmall ? place.size : nil
                // It took its size, so a later change of it is something else.
                if place.size.isWithinOnePoint(of: size) { history.sizeAsked = nil }
            }
            if history.wanted?.isWithinOnePoint(of: place) == true {
                history.forgetPlace()
                history.settled = (time, place)
                (undone, history.undone) = (history.undone, nil)
            } else if let settled = history.settled {
                // Where it belongs can have changed since, or it moved together with its display.
                let isLeft = place.isWithinOnePoint(of: settled.place) || shifts.contains { shift in
                    shift.before.intersects(settled.place)
                        && settled.place.following(shift.before, to: shift.after).isWithinOnePoint(of: place)
                }
                if isLeft {
                    (history.trouble, history.moved) = (nil, nil)
                } else if history.hidden?.isClose(to: place.origin) != true {
                    // Otherwise a slow application carried out the request to hide it late.
                    if history.moved?.place != place { history.moved = (history.moved?.time ?? time, place) }
                    history.trouble?.seen = place
                }
            }
        }
        return undone.map { nameUndone($0, "then moved back", for: window) } ?? []
    }

    /// Once it is over, macOS can have moved any window. So a click after it says nothing about those that were
    /// not touched before.
    private mutating func noteTrouble(_ text: String, at time: Duration, isOver: Bool) {
        for id in histories.keys {
            histories[id]?.note(text, at: time, lastInput)
            if isOver, histories[id]?.trouble == nil { histories[id]?.forgetPlace() }
        }
    }

    // MARK: Displays and Spaces

    private mutating func displaysChanged(
        from earlier: [ConnectedDisplay], to now: [ConnectedDisplay], at time: Duration, _ earliest: Duration
    ) -> [String] {
        for display in now {
            guard let before = earlier.first(where: { $0.key == display.key }), before.frame != display.frame else { continue }
            shifts.append((before.frame, display.frame))
        }
        noteTrouble("the displays changed", at: time, isOver: true)
        var lines: [String] = []
        for pair in pairs {
            guard let window = histories[pair.window]?.window else { continue }
            let isBetween = pair.first < time && time <= pair.second
            guard isBetween || earliest <= pair.second && pair.second < time else { continue }
            lines += name(
                4, isCertain: isBetween, "\(window.label): the displays changed between two requests to return it, and "
                    + "the second was still sent", for: window)
        }
        return lines
    }

    private mutating func spaceChanged(at time: Duration, _ earliest: Duration) -> [String] {
        lastSpace = time
        return histories.values.sorted { $0.window.id < $1.window.id }.flatMap { history in
            guard let pair = history.pair, earliest <= pair.second, pair.second < time else { return [String]() }
            return nameSpace(history.window)
        }
    }

    private mutating func nameSpace(_ window: LoggedWindow) -> [String] {
        // The windows of parktest itself need no answer from another application, and it always finds them.
        guard window.pid != ownPid else { return [] }
        return name(
            4, isCertain: false, "\(window.label): macOS changed to another Space between two requests to return it, and "
                + "the second was still sent. The window may have been on the Space that was left", for: window)
    }

    // MARK: Helpers

    private mutating func change(_ window: LoggedWindow, _ change: (inout History) -> Void) {
        change(&histories[window.id, default: History(window: window)])
    }

    private mutating func name(
        _ number: Int, isCertain: Bool = true, _ text: String, for window: LoggedWindow? = nil
    ) -> [String] {
        guard named.insert([number] + (window.map { [$0.id] } ?? [])).inserted else { return [] }
        return ["KNOWN CASE \(number)\(isCertain ? "" : " could have happened"): \(text)."]
    }
}

extension RunRequest {
    /// Whether both are steps of returning a window to the same place.
    fileprivate func hasSameGoal(as other: RunRequest) -> Bool {
        if case .position(let one) = self, case .position(let two) = other { one.isClose(to: two) } else { true }
    }
}

extension CGPoint {
    fileprivate func isClose(to other: CGPoint) -> Bool { abs(x - other.x) <= 1 && abs(y - other.y) <= 1 }
}
