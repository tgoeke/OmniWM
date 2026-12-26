import CoreGraphics
import Dispatch
import Foundation
import OmniSpaceParkSettings
import Synchronization

@testable import OmniSpaceParkCore

/// A Mac with invented displays and windows. It records every request to move a window.
final class FakeMac: Mac {
    enum Behavior: Sendable {
        case normal
        /// Answers after the time limit of a request, as macOS does for a frozen application.
        case frozen
        /// The terminal may not control it.
        case forbidden
        /// Does not answer until `thaw()`.
        case neverAnswers
        /// Answers questions, then gets stuck at the first move until `thaw()`.
        case stuckWhenMoved
        /// Refuses each request to move, without an answer.
        case givesNoAnswerWhenMoved
        case ignoresMoves
        /// Is back where it was at the next look but one.
        case movesBack
        /// Is back where it was 20 milliseconds after each move.
        case movesBackLater
        /// Is back where it was at the next look but one, which gets no answer.
        case movesBackAndStopsAnswering
        /// Halves the size of the window at the second look, once.
        case shrinksLater
        /// The owner moves and resizes it before the second look.
        case isTakenElsewhereLater
        /// Halves the size of a window that is moved, as a change of scale can.
        case shrinksWhenMoved
        /// Refuses a position until the window fits on the main display.
        case refusesUntilItFits
        case refusesToShrink
        /// Has its first size again 20 milliseconds after each change of size, as Test Fighter does.
        case growsBackLater
        /// Rounds a new size down to whole characters of 9 by 19 points, as a terminal does.
        case roundsItsSize
        case staysSmall
        case closesWhenMoved
    }

    /// Why macOS has a window, but not as on the screen.
    enum OffScreen: Sendable {
        case outsideEveryDisplay
        /// Also a window that was closed or never shown.
        case tab
        case otherSpace
        /// macOS does not say whether it is open.
        case refused
        /// The same, but it is gone at the next look, because it was just closing.
        case refusedAndGone
        /// Open at the first look. After that, macOS does not say.
        case openThenRefused
    }

    enum Request: Equatable, Sendable {
        case position(Int, CGPoint)
        case size(Int, CGSize)
    }

    struct Window: Sendable {
        var id: Int
        var pid: Int32
        var kind = AppWindow.Kind.ordinary
        var frame: CGRect
        var isReported = true
        var isListed = true
        /// Nil for a window that macOS does not have, or has as on the screen.
        var offScreen: OffScreen?
        var layer = 0
        var alpha = 1.0
        var original: CGRect
        var looks = 0
        var wasMoved = false
        var movedAt: ContinuousClock.Instant?
        var resizedAt: ContinuousClock.Instant?
        var isClosed = false
    }

    private struct State: Sendable {
        var windows: [Window] = []
        var requests: [Request] = []
        var listReads = 0
        var offScreenReads = 0
        var hiddenReads = 0
        var goesAwayAfterFirstList: Set<Int> = []
        var applications: [Application] = []
        var displaysChanged = false
        var displaysChangeBack = false
        var beforeMoving: (@Sendable (FakeMac) -> Void)?
        var afterFirstMove: (@Sendable (FakeMac) -> Void)?
    }

    let isTrusted: Bool
    let terminalName: String?
    let displays: [Display]
    let applications: [Application]
    let givesNumbers: Bool
    let numberTakes: Double
    let givesList: Bool
    let givesOffScreenList: Bool
    let ended: Set<Int32>
    let listTakes: Double
    let offScreenListTakes: Double
    private let behaviors: [Int32: Behavior]
    private let state = Mutex(State())
    private let ice = DispatchSemaphore(value: 0)

    init(
        displays: [Display] = desk, applications: [Application] = [notes, safari],
        behaviors: [Int32: Behavior] = [:], isTrusted: Bool = true, terminalName: String? = "Warp",
        givesNumbers: Bool = true, numberTakes: Double = 0, givesList: Bool = true,
        givesOffScreenList: Bool = true, ended: Set<Int32> = [], listTakes: Double = 0,
        offScreenListTakes: Double = 0
    ) {
        self.displays = displays
        self.applications = applications
        self.behaviors = behaviors
        self.isTrusted = isTrusted
        self.terminalName = terminalName
        self.givesNumbers = givesNumbers
        self.numberTakes = numberTakes
        self.givesList = givesList
        self.givesOffScreenList = givesOffScreenList
        self.ended = ended
        self.listTakes = listTakes
        self.offScreenListTakes = offScreenListTakes
        state.withLock { $0.applications = applications }
    }

    /// Windows that are added first are in front.
    @discardableResult
    func add(
        _ application: Application, _ frame: CGRect, kind: AppWindow.Kind = .ordinary, reported: Bool = true,
        listed: Bool = true, offScreen: OffScreen? = nil, layer: Int = 0, alpha: Double = 1, goesAway: Bool = false
    ) -> Int {
        state.withLock {
            let id = $0.windows.count
            $0.windows.append(
                Window(
                    id: id, pid: application.pid, kind: kind, frame: frame, isReported: reported,
                    isListed: listed && offScreen == nil, offScreen: offScreen,
                    layer: layer, alpha: alpha, original: frame))
            if goesAway { $0.goesAwayAfterFirstList.insert(id) }
            return id
        }
    }

    func thaw() { for _ in 0..<100 { ice.signal() } }

    /// Runs once, after the applications were read and before the first move.
    func beforeMoving(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.beforeMoving = change } }
    /// Runs once, as soon as a window was asked to move.
    func afterFirstMove(_ change: @escaping @Sendable (FakeMac) -> Void) { state.withLock { $0.afterFirstMove = change } }
    func change(_ window: Int, _ change: (inout Window) -> Void) { state.withLock { change(&$0.windows[window]) } }
    func hide(_ application: Application) { set(application, hidden: true) }
    func show(_ application: Application) { set(application, hidden: false) }
    private func set(_ application: Application, hidden: Bool) {
        state.withLock { state in
            for index in state.applications.indices where state.applications[index].pid == application.pid {
                state.applications[index].isHidden = hidden
            }
        }
    }
    func changeDisplays() { state.withLock { $0.displaysChanged = true } }
    /// They are back as they were after the first check.
    func changeDisplaysForAMoment() {
        state.withLock {
            $0.displaysChanged = true
            $0.displaysChangeBack = true
        }
    }

    var requests: [Request] { state.withLock { $0.requests } }
    var hiddenReads: Int { state.withLock { $0.hiddenReads } }
    var frames: [CGRect] { state.withLock { $0.windows.map(\.frame) } }

    func isRunning(_ application: Application) -> Bool { !ended.contains(application.pid) }

    func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        if ended.contains(application.pid) { throw NoAnswer() }
        switch behaviors[application.pid] {
        case .frozen: throw NoAnswer()
        case .forbidden: throw NoAnswer(isForbidden: true)
        case .neverAnswers: ice.wait()
        default: break
        }
        return state.withLock { state in
            state.windows.filter { $0.pid == application.pid && $0.isReported }
                .map { AppWindow(id: $0.id, kind: $0.kind, frame: $0.frame) }
        }
    }

    func number(of window: Int) -> Int? {
        if numberTakes > 0 { Thread.sleep(forTimeInterval: numberTakes) }
        return givesNumbers ? window + 1000 : nil
    }

    func listedWindows() -> [ListedWindow]? {
        guard givesList else { return nil }
        if listTakes > 0 { Thread.sleep(forTimeInterval: listTakes) }
        defer {
            let change = state.withLock { state in
                defer { state.beforeMoving = nil }
                return state.beforeMoving
            }
            change?(self)
        }
        return state.withLock { state in
            state.listReads += 1
            let hidden = Set(state.applications.filter(\.isHidden).map(\.pid))
            return state.windows
                .filter { $0.isListed && !$0.isClosed && $0.kind != .minimized && !hidden.contains($0.pid) }
                .filter { state.listReads == 1 || !state.goesAwayAfterFirstList.contains($0.id) }
                .map { ListedWindow(number: $0.id + 1000, pid: $0.pid, layer: $0.layer, alpha: $0.alpha, frame: $0.frame) }
        }
    }

    func offScreenWindows() -> [OffScreenWindow]? {
        guard givesOffScreenList else { return nil }
        if offScreenListTakes > 0 { Thread.sleep(forTimeInterval: offScreenListTakes) }
        return state.withLock { state in
            state.offScreenReads += 1
            let isFirst = state.offScreenReads == 1
            return state.windows.filter { $0.offScreen != nil && (isFirst || $0.offScreen != .refusedAndGone) }.map {
                let isOpen: Bool? = switch $0.offScreen {
                case .refused, .refusedAndGone: nil
                case .openThenRefused: isFirst ? true : nil
                default: $0.offScreen == .outsideEveryDisplay
                }
                let window = ListedWindow(
                    number: $0.id + 1000, pid: $0.pid, layer: $0.layer, alpha: $0.alpha, frame: $0.frame)
                return OffScreenWindow(window: window, isOpenHere: isOpen)
            }
        }
    }

    func displaysHaveChanged() -> Bool {
        state.withLock {
            defer { if $0.displaysChangeBack { $0.displaysChanged = false } }
            return $0.displaysChanged
        }
    }

    func isHidden(_ application: Application) throws(NoAnswer) -> Bool {
        state.withLock { state in
            state.hiddenReads += 1
            return state.applications.contains { $0.pid == application.pid && $0.isHidden }
        }
    }

    func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? {
        state.withLock { state in
            let found = state.windows[window]
            return found.isClosed ? nil : AppWindow(id: window, kind: found.kind, frame: found.frame)
        }
    }

    func frame(of window: Int) throws(NoAnswer) -> CGRect? {
        let frame = state.withLock { state -> Result<CGRect?, NoAnswer> in
            state.windows[window].looks += 1
            let looks = state.windows[window].looks
            switch behavior(of: state.windows[window]) {
            case .movesBack where looks > 1:
                state.windows[window].frame = state.windows[window].original
            case .movesBackAndStopsAnswering where looks > 1:
                state.windows[window].frame = state.windows[window].original
                return .failure(NoAnswer())
            case .movesBackLater:
                if let movedAt = state.windows[window].movedAt, .now - movedAt >= .milliseconds(20) {
                    state.windows[window].frame = state.windows[window].original
                }
            case .growsBackLater:
                if let resizedAt = state.windows[window].resizedAt, .now - resizedAt >= .milliseconds(20) {
                    state.windows[window].frame.size = state.windows[window].original.size
                }
            case .isTakenElsewhereLater where looks == 2:
                state.windows[window].frame = elsewhere
            case .shrinksLater where looks == 2:
                state.windows[window].frame.size.width /= 2
                state.windows[window].frame.size.height /= 2
            default: break
            }
            return .success(state.windows[window].isClosed ? nil : state.windows[window].frame)
        }
        return try frame.get()
    }

    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        let behavior = state.withLock { state in
            state.requests.append(.position(window, position))
            return self.behavior(of: state.windows[window])
        }
        if behavior == .stuckWhenMoved { ice.wait() }
        if behavior == .givesNoAnswerWhenMoved { throw NoAnswer() }
        defer {
            let change = state.withLock { state in
                defer { state.afterFirstMove = nil }
                return state.afterFirstMove
            }
            change?(self)
        }
        state.withLock { state in
            switch behavior {
            case .ignoresMoves: return
            case .closesWhenMoved: state.windows[window].isClosed = true
            case .refusesUntilItFits:
                let size = state.windows[window].frame.size
                guard let area = displays.target?.usable, size.width <= area.width, size.height <= area.height
                else { return }
            case .shrinksWhenMoved where !state.windows[window].wasMoved:
                state.windows[window].frame.size.width /= 2
                state.windows[window].frame.size.height /= 2
            default: break
            }
            state.windows[window].wasMoved = true
            state.windows[window].movedAt = .now
            state.windows[window].frame.origin = position
        }
    }

    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        state.withLock { state in
            state.requests.append(.size(window, size))
            let behavior = behavior(of: state.windows[window])
            if behavior == .ignoresMoves || behavior == .refusesToShrink { return }
            state.windows[window].resizedAt = .now
            state.windows[window].frame.size = switch behavior {
            case .roundsItsSize:
                CGSize(width: (size.width / 9).rounded(.down) * 9, height: (size.height / 19).rounded(.down) * 19)
            case .staysSmall: CGSize(width: 400, height: 300)
            default: size
            }
        }
    }

    private func behavior(of window: Window) -> Behavior { behaviors[window.pid] ?? .normal }
}

func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: width, height: height)
}

func app(_ pid: Int32, _ name: String, id: String? = nil, hidden: Bool = false, background: Bool = false) -> Application {
    Application(pid: pid, name: name, bundleID: id, isHidden: hidden, isBackground: background)
}

let notes = app(1, "Notes")
let safari = app(2, "Safari")

let mainArea = rect(0, 30, 3360, 1860)
let center = Display(vendor: 1, product: 1, isMain: true, frame: rect(0, 0, 3360, 1890), usable: mainArea)
let right = Display(
    vendor: 2, product: 2, isMain: false, frame: rect(3360, -1079, 1692, 3008), usable: rect(3360, -1049, 1692, 2978))
let parking = Display(
    vendor: ParkingDisplay.vendor, product: ParkingDisplay.product, isMain: false,
    frame: rect(5052, 1929, 1920, 3900), usable: rect(5052, 1959, 1920, 3870))
let desk = [center, right]

/// Almost entirely past the right edge of the desk.
let lost = rect(5051, 200, 800, 600)
let inView = rect(3500, 100, 900, 700)
/// Usable, on the main display.
let elsewhere = rect(500, 300, 900, 700)

func gather(_ arguments: [String] = [], on mac: FakeMac, limits: Limits? = nil) throws -> Report {
    var quick = Limits(Settings())
    quick.settle = .zero
    return Gather(try GatherOptions(arguments), limits: limits ?? quick, start: .now).run(on: mac)
}
