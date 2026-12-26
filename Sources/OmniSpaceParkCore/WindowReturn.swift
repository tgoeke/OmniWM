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
    /// For a window that is not back.
    var asEnd: WindowEnd {
        switch self {
        case .open, .noAnswer, .noPlace: .notBack
        case .notShown, .notReported: .notInView
        case .gone: .closed
        }
    }
}

/// How often a window was seen back, and then somewhere else without a request in between.
struct SelfMoves: Equatable {
    private(set) var count = 0
    /// It has left too often, so it is not asked to return any more.
    private(set) var isGivenUp = false
    /// When it was last seen back, since the last request and the last change of the displays.
    private(set) var backAt: Duration?

    mutating func forget() { backAt = nil }

    /// Says whether it is given up now. Another size in the same place is no move.
    mutating func see(_ frame: CGRect, at time: Duration, target: CGRect, most: Int) -> Bool {
        if frame.isWithinOnePoint(of: target) {
            backAt = time
            return false
        }
        defer { backAt = nil }
        guard backAt != nil, !isGivenUp, !CGRect(origin: frame.origin, size: target.size).isWithinOnePoint(of: target)
        else { return false }
        count += 1
        isGivenUp = count >= most
        return isGivenUp
    }
}

/// The applications that kept a look at several windows waiting.
struct SilentApplications {
    private static let mostRefusals = 3
    /// For one request. A refusal that comes at once does not keep anything waiting.
    let request: Duration
    private var refusals: [Int32: Int] = [:]

    init(request: Duration) { self.request = request }

    func contains(_ pid: Int32) -> Bool { refusals[pid, default: 0] >= Self.mostRefusals }

    mutating func note(_ pid: Int32, after time: Duration, answers: Bool) {
        refusals[pid, default: 0] += answers ? (time >= request / 2 ? 1 : 0) : Self.mostRefusals
    }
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

    /// For several windows, one after the other. An application that answers nothing at all is asked only once,
    /// and one that does not answer for some of its windows only a few times.
    func state(of window: SavedWindows.Window, skipping silent: inout SilentApplications) -> WindowState {
        if silent.contains(window.pid) { return .noAnswer }
        let start = awake
        let state = state(of: window)
        if case .noAnswer = state {
            let time = awake - start
            silent.note(window.pid, after: time, answers: answers(window.pid))
        }
        return state
    }

    /// Whether a window that was given up can stay there: wholly on these displays, also across an edge between
    /// two, and with a usable piece that neither the menu bar nor the Dock covers.
    func canStay(_ window: CGRect, on displays: [ConnectedDisplay]) -> Bool {
        let whole = displays.map {
            Display(vendor: $0.vendor, product: $0.product, isMain: $0.isMain, frame: $0.frame, usable: $0.frame)
        }
        return whole.showAll(of: window) && usableDisplays(displays).haveInView(window)
    }

    /// Moves a window, and corrects its size if that changed on the way. Stops if the Mac sleeps,
    /// because the displays must be steady first. Says nothing about where the window is afterwards.
    /// `mayCorrect` is asked after each wait, because the owner can have hidden the window meanwhile.
    /// `mayAsk` is asked right before every request, and without it nothing is asked for.
    /// `noticing` gets every wrong size that it saw.
    func put(
        _ window: Int, at target: CGRect, limits: ParkingLimits, mayAsk: () -> Bool = { true }, mayCorrect: () -> Bool = { true },
        noticing: (CGSize) -> Void = { _ in }
    ) throws(NoAnswer) {
        let mark = sleepMark
        func look(at size: CGSize) { if !size.isWithinOnePoint(of: target.size) { noticing(size) } }
        func place() throws(NoAnswer) { if mayAsk() { try setPosition(target.origin, of: window) } }
        func resize(to size: CGSize) throws(NoAnswer) { if mayAsk() { try setSize(size, of: window) } }
        if let size = frame(of: window)?.size { look(at: size) }
        try place()
        // A window in its place with another size is corrected at once, so that nobody sees it change later.
        _ = wait(for: window, limits: limits) { frame in
            look(at: frame.size)
            return CGRect(origin: frame.origin, size: target.size).isWithinOnePoint(of: target)
        }
        let arrived = frame(of: window)
        if let arrived { look(at: arrived.size) }
        if let arrived, !arrived.isWithinOnePoint(of: target), !hasSlept(since: mark), mayCorrect() {
            // The size can change on the way to a display with another scale.
            try resize(to: target.size)
            try place()
            _ = wait(for: window, limits: limits) { $0.isWithinOnePoint(of: target) }
        }
        if let now = frame(of: window), !hasSlept(since: mark), let other = target.size.stepOnTheWay(from: now.size), mayCorrect() {
            // At the edge between two displays, macOS can accept the size and change nothing.
            // It takes another size, and then the right one.
            try resize(to: other)
            _ = wait(for: window, limits: limits) { $0.size != now.size }
            guard !hasSlept(since: mark), mayCorrect() else { return }
            try resize(to: target.size)
            try place()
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
    func isWithinOnePoint(of other: CGSize) -> Bool {
        abs(width - other.width) <= 1 && abs(height - other.height) <= 1
    }

    /// A size to ask for before this one: smaller where the other size is too large. Nil if it is not.
    /// Never further from this one than the other size is, because the application may then refuse this one.
    /// One that is too small is left, because an application may refuse to make it larger, but not smaller.
    func stepOnTheWay(from other: CGSize) -> CGSize? {
        func step(to length: CGFloat, from other: CGFloat) -> CGFloat {
            let sizeStep = 30.0
            return other - length > 1 ? max(1, length - min(sizeStep, other - length)) : length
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
