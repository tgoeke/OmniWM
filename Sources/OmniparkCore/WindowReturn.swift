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
            let reported = try windows(of: application).first { $0.id == window.number }
            if reported == nil, owner == nil { return .gone }
            if let reported, application.isHidden || reported.kind == .minimized { return .notShown }
            guard let frame = frame(of: window.number) else { return .noPlace }
            return reported == nil ? .notReported(frame) : .open(frame)
        } catch {
            return .noAnswer
        }
    }

    /// Moves a window, and corrects its size if that changed on the way. Stops if the Mac sleeps,
    /// because the displays must be steady first. Says nothing about where the window is afterwards.
    /// `mayCorrect` is asked after the wait for the first move, because the owner can have hidden the window meanwhile.
    func put(
        _ window: Int, at target: CGRect, limits: ParkingLimits, mayCorrect: () -> Bool = { true }
    ) throws(NoAnswer) {
        let mark = sleepMark
        try setPosition(target.origin, of: window)
        // A window in its place with another size is corrected at once, so that nobody sees it change later.
        _ = wait(for: window, limits: limits) { CGRect(origin: $0.origin, size: target.size).isWithinOnePoint(of: target) }
        if let now = frame(of: window), !now.isWithinOnePoint(of: target), !hasSlept(since: mark), mayCorrect() {
            // The size can change on the way to a display with another scale.
            try setSize(target.size, of: window)
            try setPosition(target.origin, of: window)
            _ = wait(for: window, limits: limits) { $0.isWithinOnePoint(of: target) }
        }
        if let now = frame(of: window), !hasSlept(since: mark), let smaller = target.size.smallerStep(from: now.size), mayCorrect() {
            // At the edge between two displays, macOS can accept the size and change nothing.
            // It takes a smaller size, and then the right one.
            try setSize(smaller, of: window)
            _ = wait(for: window, limits: limits) { $0.size != now.size }
            guard !hasSlept(since: mark) else { return }
            try setSize(target.size, of: window)
            try setPosition(target.origin, of: window)
            _ = wait(for: window, limits: limits) { $0.isWithinOnePoint(of: target) }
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
    /// A size on the way from a larger one to this one, smaller by a clear step where the other is larger.
    /// Nil if the other is not larger.
    func smallerStep(from other: CGSize) -> CGSize? {
        let sizeStep = 30.0
        let (isWider, isHigher) = (other.width > width + 1, other.height > height + 1)
        guard isWider || isHigher else { return nil }
        return CGSize(
            width: isWider ? max(1, width - sizeStep) : width, height: isHigher ? max(1, height - sizeStep) : height)
    }
}

extension CGRect {
    /// The same place on a display that is somewhere else now.
    func following(_ display: CGRect, to now: CGRect) -> CGRect {
        offsetBy(dx: now.minX - display.minX, dy: now.minY - display.minY)
    }
}
