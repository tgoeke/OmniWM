import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import TestAppCore

/// Passes everything on to another Mac, and tells the log about it. It asks no application for anything and
/// changes no answer. It waits only for the disk, for a limited time, after a request to move a window. What it reads by itself are clocks and the time of the last click or key press.
@MainActor
public final class LoggedParkingMac: ParkingMac {
    private let mac: any ParkingMac
    private let log: RunLog
    private var windows: [Int: LoggedWindow] = [:]
    private var places: [Int: CGRect] = [:]
    private var wanted: [Int: CGRect] = [:]
    /// The last ones that macOS listed.
    private var displays: [ConnectedDisplay]?
    private var areDisplaysListed = true
    private var input: Duration
    private var seenSpaces = 0
    private var hasNotedStop = false
    private var sleep: SleepMark
    /// The clocks at the last look at them, before a sleep that is noticed later.
    private var lastLook: Duration
    /// The waits since the last look at the displays, with the end of the wait before each. macOS reports
    /// changes only during a wait.
    private var waits: [(earlierEnd: Duration, start: Duration, end: Duration)] = []
    private var waitEnd: Duration

    /// Two times that are closer together are the same.
    private static let sameTime = Duration.clockTolerance / 50

    public init(_ mac: any ParkingMac, log: RunLog) {
        self.mac = mac
        self.log = log
        sleep = mac.sleepMark
        (input, lastLook, waitEnd) = (mac.awake, mac.awake, mac.awake)
    }

    // MARK: The log

    /// `time` is one of `awake`, not later than now.
    private func add(_ event: RunEvent, at time: Duration? = nil) {
        let awake = mac.awake
        let time = time ?? awake
        log.add(event, at: time, onTheWall: mac.now - (awake - time))
    }

    /// For what no call shows.
    private func look() {
        noteInput(mac.lastInput)
        if mac.hasSlept(since: sleep) {
            let time = mac.now - mac.awake - sleep.time
            if time > .clockTolerance {
                // The key that woke the Mac was pressed after this.
                add(.sleep(for: time), at: lastLook)
            } else if mac.isAsleep {
                add(.sleep(for: nil))
            }
            sleep = mac.sleepMark
        }
        lastLook = mac.awake
    }

    private func noteInput(_ time: Duration?) {
        guard let time, time > input + Self.sameTime else { return }
        input = time
        add(.input, at: min(time, mac.awake))
    }

    /// If a report came as soon as a wait began, macOS can have held it back since the wait before.
    private func earliest(for time: Duration) -> Duration {
        guard let wait = waits.last(where: { $0.start <= time }), time <= wait.end else { return waitEnd }
        return time - wait.start <= Self.sameTime ? wait.earlierEnd : time
    }

    private func known(_ number: Int) -> LoggedWindow {
        windows[number] ?? LoggedWindow(id: number, number: number, application: "Unknown application", pid: nil)
    }

    private func know(_ number: Int, _ application: String, _ pid: Int32) {
        windows[number] = LoggedWindow(id: number, number: number, application: application, pid: pid)
    }

    public func note(_ note: RunNote) {
        switch note {
        case .known(let number, let application, let pid): know(number, application, pid)
        case .wanted(let number, let place):
            guard wanted.updateValue(place, forKey: number) != place else { return }
            add(.wanted(known(number), place))
        case .lookBegan: add(.lookBegan)
        case .lookEnded(let windows): add(.lookEnded(windows: windows))
        case .watchEnded: add(.watchEnded)
        case .gaveUp(let number, let times): add(.gaveUp(known(number), times: times))
        case .ended(let number, let end): add(.ended(known(number), end))
        }
    }

    // MARK: Requests and places

    public func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        try ask(window, .position(position)) { () throws(NoAnswer) in try mac.setPosition(position, of: window) }
    }

    public func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        try ask(window, .size(size)) { () throws(NoAnswer) in try mac.setSize(size, of: window) }
    }

    private func ask(_ number: Int, _ request: RunRequest, _ change: () throws(NoAnswer) -> Void) throws(NoAnswer) {
        look()
        // Before the request, so that the log has it even if parktest is killed while it waits for the answer. But
        // nothing waits for the disk here, because parktest has just checked that it may still move the window.
        add(.asked(known(number), request, from: places[number]))
        // Between two moves, so that the log keeps up. Not after a size, because a position follows at once.
        defer { if case .position = request { log.catchUp() } }
        if log.wasInterrupted { throw NoAnswer() }
        let start = mac.awake
        do throws(NoAnswer) { try change() } catch {
            add(.answered(known(number), after: mac.awake - start, isAnswered: false))
            throw error
        }
        add(.answered(known(number), after: mac.awake - start, isAnswered: true))
    }

    public func frame(of window: Int) -> CGRect? {
        let frame = mac.frame(of: window)
        if let frame { places[window] = frame }
        add(.place(known(window), frame))
        return frame
    }

    public func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        let windows = try mac.windows(of: application)
        for window in windows {
            know(window.id, application.name, application.pid)
            places[window.id] = window.frame
        }
        return windows
    }

    public func window(_ number: Int, of application: Application) throws(NoAnswer) -> AppWindow? {
        if windows[number] == nil { know(number, application.name, application.pid) }
        let window: AppWindow?
        do throws(NoAnswer) { window = try mac.window(number, of: application) } catch {
            add(.notReported(known(number)))
            throw error
        }
        if let window {
            let isShown = !application.isHidden && window.kind != .minimized
            add(.reported(known(number), window.frame, isShown: isShown))
        }
        return window
    }

    public func answers(_ pid: Int32) -> Bool {
        let answers = mac.answers(pid)
        add(.answers(pid: pid, answers))
        return answers
    }

    public func openOwnWindows(at frames: [CGRect]) -> [Int] {
        let numbers = mac.openOwnWindows(at: frames)
        for number in numbers { know(number, "parktest", mac.pid) }
        return numbers
    }

    // MARK: Time, displays and the owner

    public func wait(_ duration: Duration) {
        look()
        let start = mac.awake
        mac.wait(duration)
        waits.append((waitEnd, start, mac.awake))
        waitEnd = mac.awake
        look()
        for time in mac.spaceChanges.dropFirst(seenSpaces) { add(.space(earliest: earliest(for: time)), at: time) }
        seenSpaces = mac.spaceChanges.count
    }

    public func readings() -> [DisplayReading] {
        let readings = mac.readings()
        look()
        for reading in readings {
            let time = min(mac.awake, mac.awake - (mac.now - reading.time))
            // Compared in the same way as by the code that moves windows.
            guard let now = reading.displays?.physical.recognizing((displays ?? []).map { ($0.key, $0.frame) })
                .map({ $0.completed(from: displays ?? []) })
            else {
                if areDisplaysListed { add(.displaysNotListed, at: time) }
                areDisplaysListed = false
                continue
            }
            defer { (displays, areDisplaysListed) = (now, true) }
            // The first ones are those of the start.
            guard let displays, now.arrangement != displays.arrangement else { continue }
            add(.displays(now, before: displays, earliest: earliest(for: time)), at: time)
        }
        add(.lookedAtDisplays)
        waits = []
        return readings
    }

    public var lastInput: Duration? {
        let time = mac.lastInput
        noteInput(time)
        return time
    }

    public var stopWasRequested: Bool {
        let isRequested = mac.stopWasRequested
        if isRequested, !hasNotedStop {
            hasNotedStop = true
            add(.stopRequested)
        }
        return isRequested
    }

    public func say(_ text: String) {
        mac.say(text)
        add(.said(text))
    }

    // MARK: Passed on only

    public func lock() -> LockResult { mac.lock() }
    public var applications: [Application] { mac.applications }
    public var runningWindowManagers: [WindowManager] { mac.runningWindowManagers }
    public var gatherWindows: String? { mac.gatherWindows }
    public var missingDisplayParts: [String] { mac.missingDisplayParts }
    public var canNumberWindows: Bool { mac.canNumberWindows }
    public var isTrusted: Bool { mac.isTrusted }
    public var terminalName: String? { mac.terminalName }
    public var terminalPid: Int32? { mac.terminalPid }

    // After an interruption, the saved positions stay as they are.
    public func save(_ data: Data) -> SavedChange { log.beginEnding() ? mac.save(data) : .failed }
    public func isSaved(_ data: Data) -> Bool { mac.isSaved(data) }
    public func readSaved() throws(Unreadable) -> Data? { try mac.readSaved() }
    public func deleteSaved() -> SavedChange { log.beginEnding() ? mac.deleteSaved() : .failed }
    public func setSavedAside() -> (change: SavedChange, path: String) {
        log.beginEnding() ? mac.setSavedAside() : (.failed, savedPath)
    }
    public func setAsideFiles() throws(Unreadable) -> [SetAsideFile] { try mac.setAsideFiles() }
    public var savedPath: String { mac.savedPath }
    public var date: Date { mac.date }
    public var macStart: String? { mac.macStart }
    public var pid: Int32 { mac.pid }
    public func processStart(of pid: Int32) throws(NoAnswer) -> Int? { try mac.processStart(of: pid) }

    public var now: Duration { mac.now }
    public var awake: Duration { mac.awake }
    public var sleeps: Int { mac.sleeps }
    public var isAsleep: Bool { mac.isAsleep }
    public var isScreenAsleep: Bool { mac.isScreenAsleep }
    public var spaceChanges: [Duration] { mac.spaceChanges }

    public func usableArea(of display: UInt32) -> CGRect? { mac.usableArea(of: display) }
    public func createParkingDisplay() -> UInt32? { mac.createParkingDisplay() }
    public func setOrigins(_ origins: [UInt32: CGPoint]) -> Bool { mac.setOrigins(origins) }
    public func removeParkingDisplay() { mac.removeParkingDisplay() }

    public func closeOwnWindows() { mac.closeOwnWindows() }
    public func listedWindows() -> [ListedWindow]? { mac.listedWindows() }
    public func owner(of window: Int) throws(NoAnswer) -> Int32? { try mac.owner(of: window) }

    public func hasTestApp(_ kind: TestAppKind) -> Bool { mac.hasTestApp(kind) }
    public func startTestApp(_ kind: TestAppKind, _ arguments: [String]) -> Bool { mac.startTestApp(kind, arguments) }
    public var testApp: TestAppStatus? { mac.testApp }
    public func quitTestApp() { mac.quitTestApp() }
    public func killTestApp() { mac.killTestApp() }
    public func forgetSavedPosition() -> Bool { mac.forgetSavedPosition() }
}

extension RunLog {
    /// For one run of `parktest`, with the known cases. Reading 200 windows takes a small part of the tenth of the
    /// watch that is allowed here, so only a watch that takes clearly longer than its setting is slow.
    public convenience init(
        _ title: String, of settings: Settings, pid: Int32, to writer: any LogWriter, start: Date
    ) {
        let limits = ParkingLimits(settings)
        self.init(title, pid: pid, to: writer, start: start, slowLook: max(limits.returnPause, limits.movingLate / 10))
    }
}
