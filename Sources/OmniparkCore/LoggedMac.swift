import CoreGraphics
import Synchronization

/// The same as `LoggedParkingMac`, for `gather-windows`. Applications are asked by several threads at once.
public final class LoggedMac: Mac {
    private struct State: Sendable {
        var windows: [Int: LoggedWindow] = [:]
        var places: [Int: CGRect] = [:]
        var input = Duration.zero
        var hasNotedDisplays = false
    }

    private let mac: any Mac
    private let log: RunLog
    private let start: ContinuousClock.Instant
    /// How long ago somebody last clicked or pressed a key.
    private let inputAgo: @Sendable () -> Duration?
    private let state = Mutex(State())

    /// Two times that are closer together are the same.
    private static let sameTime = Duration.clockTolerance / 50

    public init(
        _ mac: any Mac, log: RunLog, start: ContinuousClock.Instant, inputAgo: @escaping @Sendable () -> Duration?
    ) {
        self.mac = mac
        self.log = log
        self.start = start
        self.inputAgo = inputAgo
    }

    private var now: Duration { start.duration(to: .now) }

    private func add(_ event: RunEvent, at time: Duration? = nil) {
        let time = time ?? now
        log.add(event, at: time, onTheWall: time)
    }

    private func noteInput() {
        guard let ago = inputAgo() else { return }
        let time = now - ago
        let isNew = state.withLock { state in
            guard time > state.input + Self.sameTime else { return false }
            state.input = time
            return true
        }
        if isNew { add(.input, at: time) }
    }

    private func known(_ window: Int) -> LoggedWindow {
        state.withLock { $0.windows[window] }
            ?? LoggedWindow(id: window, number: nil, application: "Unknown application", pid: nil)
    }

    private func saw(_ window: Int, at frame: CGRect?) {
        if let frame { state.withLock { $0.places[window] = frame } }
        add(.place(known(window), frame))
    }

    // MARK: Requests and places

    public func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        try ask(window, .position(position)) { () throws(NoAnswer) in try mac.setPosition(position, of: window) }
    }

    public func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        try ask(window, .size(size)) { () throws(NoAnswer) in try mac.setSize(size, of: window) }
    }

    private func ask(_ window: Int, _ request: RunRequest, _ change: () throws(NoAnswer) -> Void) throws(NoAnswer) {
        noteInput()
        let from = state.withLock { $0.places[window] }
        // Nothing waits for the disk here, because the run has just checked that it may still move the window.
        add(.asked(known(window), request, from: from))
        // Between two moves, so that the log keeps up. Not after a size, because a position follows at once.
        defer { if case .position = request { log.catchUp() } }
        if log.wasInterrupted { throw NoAnswer() }
        let start = now
        do throws(NoAnswer) { try change() } catch {
            add(.answered(known(window), after: now - start, isAnswered: false))
            throw error
        }
        add(.answered(known(window), after: now - start, isAnswered: true))
    }

    public func frame(of window: Int) throws(NoAnswer) -> CGRect? {
        let frame = try mac.frame(of: window)
        noteInput()
        saw(window, at: frame)
        return frame
    }

    public func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? {
        let found = try mac.look(at: window, inHiddenApplication: inHiddenApplication)
        saw(window, at: found?.frame)
        return found
    }

    public func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        let windows = try mac.windows(of: application)
        state.withLock { state in
            for window in windows {
                state.windows[window.id] = LoggedWindow(
                    id: window.id, number: window.number, application: application.name, pid: application.pid)
                state.places[window.id] = window.frame
            }
        }
        return windows
    }

    public func number(of window: Int) throws(NoAnswer) -> Int? {
        let number = try mac.number(of: window)
        state.withLock { state in
            guard let known = state.windows[window] else { return }
            state.windows[window] = LoggedWindow(
                id: known.id, number: number, application: known.application, pid: known.pid)
        }
        return number
    }

    public func displaysHaveChanged() -> Bool {
        let haveChanged = mac.displaysHaveChanged()
        let isNew = state.withLock { state in
            defer { state.hasNotedDisplays = state.hasNotedDisplays || haveChanged }
            return haveChanged && !state.hasNotedDisplays
        }
        if isNew { add(.displaysDiffer) }
        return haveChanged
    }

    // MARK: Passed on only

    public var isTrusted: Bool { mac.isTrusted }
    public var terminalName: String? { mac.terminalName }
    public var displays: [Display] { mac.displays }
    public var applications: [Application] { mac.applications }
    public func isRunning(_ application: Application) -> Bool { mac.isRunning(application) }
    public func listedWindows() -> [ListedWindow]? { mac.listedWindows() }
    public func offScreenWindows() -> [OffScreenWindow]? { mac.offScreenWindows() }
    public func isHidden(_ application: Application) throws(NoAnswer) -> Bool { try mac.isHidden(application) }
}
