import CoreGraphics

/// What macOS and the application say about a saved window.
enum WindowState {
    case open(CGRect)
    /// Its application lists it, but it is minimized or hidden.
    case notShown
    /// It exists, but its application does not list it. macOS says no more about a window on another
    /// Space than about one that was closed and kept.
    case notReported(CGRect)
    /// Its application quit or closed it.
    case gone
    case noAnswer
    /// It exists, but macOS gave no place for it.
    case noPlace

    var frame: CGRect? {
        switch self {
        case .open(let frame), .notReported(let frame): frame
        case .notShown, .gone, .noAnswer, .noPlace: nil
        }
    }
    var isOpen: Bool { if case .open = self { true } else { false } }
    var isGone: Bool { if case .gone = self { true } else { false } }
}

extension Duration {
    /// Nothing waits for this long, so it is not a setting. The two clocks are read one after the other,
    /// and a smaller difference between them does not show that the Mac slept.
    static let clockTolerance = Duration.milliseconds(500)
}

/// How often macOS announced sleep, and how long the Mac slept in all.
struct SleepMark: Equatable {
    var count: Int
    var time: Duration
}

extension ParkingMac {
    var sleepMark: SleepMark { SleepMark(count: sleeps, time: now - awake) }

    /// Whether the Mac slept, or is about to. The two clocks show it even if the announcement comes late.
    func hasSlept(since mark: SleepMark) -> Bool {
        sleeps != mark.count || now - awake - mark.time > .clockTolerance
    }
}

/// The steps that return a window, for the end of a test and for `parktest restore`.
extension ParkingMac {
    /// Only a window of the same process counts.
    func state(of window: SavedWindows.Window) -> WindowState {
        do {
            guard try processStart(of: window.pid) == window.processStart else { return .gone }
            // Another application can have the number of a window that was closed.
            let owner = try owner(of: window.number)
            if let owner, owner != window.pid { return .gone }
            let application = applications.first { $0.pid == window.pid }
                ?? Application(
                    pid: window.pid, name: window.application, bundleID: nil, isHidden: false, isBackground: false)
            let reported = try self.window(window.number, of: application)
            if reported == nil, owner == nil { return .gone }
            if let reported, application.isHidden || reported.kind == .minimized { return .notShown }
            guard let frame = frame(of: window.number) else { return .noPlace }
            return reported == nil ? .notReported(frame) : .open(frame)
        } catch {
            return .noAnswer
        }
    }

    /// For several windows, one after the other. An application that answers nothing at all is asked only once.
    func state(of window: SavedWindows.Window, skipping silent: inout Set<Int32>) -> WindowState {
        if silent.contains(window.pid) { return .noAnswer }
        let state = state(of: window)
        if case .noAnswer = state, !answers(window.pid) { silent.insert(window.pid) }
        return state
    }

    /// Moves a window, and corrects its size if that changed on the way. Stops if the Mac sleeps,
    /// because the displays must be steady first. Says nothing about where the window is afterwards.
    /// `mayCorrect` is asked after each wait, because the owner can have hidden the window meanwhile.
    /// `noticing` gets every wrong size that it saw.
    func put(
        _ window: Int, at target: CGRect, limits: ParkingLimits, mayCorrect: () -> Bool = { true },
        noticing: (CGSize) -> Void = { _ in }
    ) throws(NoAnswer) {
        let mark = sleepMark
        func look() {
            guard let size = frame(of: window)?.size, !size.isWithinOnePoint(of: target.size) else { return }
            noticing(size)
        }
        look()
        try setPosition(target.origin, of: window)
        // A window in its place with another size is corrected at once, so that nobody sees it change later.
        _ = wait(for: window, limits: limits) { CGRect(origin: $0.origin, size: target.size).isWithinOnePoint(of: target) }
        look()
        if let now = frame(of: window), !now.isWithinOnePoint(of: target), !hasSlept(since: mark), mayCorrect() {
            // The size can change on the way to a display with another scale.
            try setSize(target.size, of: window)
            try setPosition(target.origin, of: window)
            _ = wait(for: window, limits: limits) { $0.isWithinOnePoint(of: target) }
        }
        if let now = frame(of: window), !hasSlept(since: mark), let other = target.size.stepOnTheWay(from: now.size), mayCorrect() {
            // At the edge between two displays, macOS can accept the size and change nothing.
            // It takes another size, and then the right one.
            // An application can refuse the right size and take the other one. Then the size from before was better.
            let isCloser = { (size: CGSize) in now.size.distance(to: target.size) < size.distance(to: target.size) }
            try setSize(other, of: window)
            _ = wait(for: window, limits: limits) { $0.size != now.size }
            guard !hasSlept(since: mark), mayCorrect() else { return }
            try setSize(target.size, of: window)
            try setPosition(target.origin, of: window)
            _ = wait(for: window, limits: limits) { $0.isWithinOnePoint(of: target) }
            guard let last = frame(of: window), isCloser(last.size), !hasSlept(since: mark), mayCorrect() else { return }
            try setSize(now.size, of: window)
            try setPosition(target.origin, of: window)
        }
    }

    func wait(for window: Int, limits: ParkingLimits, until isDone: (CGRect) -> Bool) -> Bool {
        let end = awake + limits.arriving
        while true {
            guard let frame = frame(of: window) else { return false }
            if isDone(frame) { return true }
            guard awake < end else { return false }
            wait(limits.pause)
        }
    }
}

extension CGSize {
    func distance(to other: CGSize) -> CGFloat { max(abs(width - other.width), abs(height - other.height)) }

    func isWithinOnePoint(of other: CGSize) -> Bool { distance(to: other) <= 1 }

    /// A size to ask for before this one. Where the other size is wrong, it is clearly smaller than this one and
    /// clearly different from the other. Nil if the other is right.
    func stepOnTheWay(from other: CGSize) -> CGSize? {
        func step(to length: CGFloat, from other: CGFloat) -> CGFloat {
            let sizeStep = 30.0
            guard abs(other - length) > 1 else { return length }
            let isTaken = abs(length - sizeStep - other) < sizeStep / 2
            return max(1, length - (isTaken ? 2 : 1) * sizeStep)
        }
        let size = CGSize(width: step(to: width, from: other.width), height: step(to: height, from: other.height))
        return size == self ? nil : size
    }
}

extension CGRect {
    /// The same place on a display that is somewhere else now.
    func following(_ display: CGRect, to now: CGRect) -> CGRect {
        offsetBy(dx: now.minX - display.minX, dy: now.minY - display.minY)
    }
}
