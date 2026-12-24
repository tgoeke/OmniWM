import CoreGraphics
import Dispatch
import Foundation
import OmniparkSettings
import Synchronization

@testable import OmniparkCore

/// A Mac with invented displays and windows. It records every request to move a window.
final class FakeMac: Mac {
    enum Behavior: Sendable {
        case normal
        /// Answers after the time limit of a request, as macOS does for a frozen application.
        case frozen
        /// Does not answer until `thaw()`.
        case neverAnswers
        /// Answers questions, then gets stuck at the first move until `thaw()`.
        case stuckWhenMoved
        case ignoresMoves
        /// Is back where it was at the next look but one.
        case movesBack
        /// Is back where it was 20 milliseconds after each move.
        case movesBackLater
        /// Halves the size of the window at the second look, once.
        case shrinksLater
        /// Halves the size of a window that is moved, as a change of scale can.
        case shrinksWhenMoved
        /// Refuses a position until the window fits on the main display.
        case refusesUntilItFits
        case refusesToShrink
        case closesWhenMoved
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
        var layer = 0
        var alpha = 1.0
        var original: CGRect
        var looks = 0
        var wasMoved = false
        var movedAt: ContinuousClock.Instant?
        var isClosed = false
    }

    private struct State: Sendable {
        var windows: [Window] = []
        var requests: [Request] = []
        var listReads = 0
        var goesAwayAfterFirstList: Set<Int> = []
    }

    let isTrusted: Bool
    let terminalName: String?
    let displays: [Display]
    let applications: [Application]
    let givesList: Bool
    let ended: Set<Int32>
    let listTakes: Double
    private let behaviors: [Int32: Behavior]
    private let state = Mutex(State())
    private let ice = DispatchSemaphore(value: 0)

    init(
        displays: [Display] = desk, applications: [Application] = [notes, safari],
        behaviors: [Int32: Behavior] = [:], isTrusted: Bool = true, terminalName: String? = "Warp",
        givesList: Bool = true, ended: Set<Int32> = [], listTakes: Double = 0
    ) {
        self.displays = displays
        self.applications = applications
        self.behaviors = behaviors
        self.isTrusted = isTrusted
        self.terminalName = terminalName
        self.givesList = givesList
        self.ended = ended
        self.listTakes = listTakes
    }

    /// Windows that are added first are in front.
    @discardableResult
    func add(
        _ application: Application, _ frame: CGRect, kind: AppWindow.Kind = .ordinary, reported: Bool = true,
        listed: Bool = true, layer: Int = 0, alpha: Double = 1, goesAway: Bool = false
    ) -> Int {
        state.withLock {
            let id = $0.windows.count
            $0.windows.append(
                Window(
                    id: id, pid: application.pid, kind: kind, frame: frame, isReported: reported,
                    isListed: listed && kind != .minimized && !application.isHidden,
                    layer: layer, alpha: alpha, original: frame))
            if goesAway { $0.goesAwayAfterFirstList.insert(id) }
            return id
        }
    }

    func thaw() { for _ in 0..<100 { ice.signal() } }

    var requests: [Request] { state.withLock { $0.requests } }
    var frames: [CGRect] { state.withLock { $0.windows.map(\.frame) } }

    func isRunning(_ application: Application) -> Bool { !ended.contains(application.pid) }

    func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        if ended.contains(application.pid) { throw NoAnswer() }
        switch behaviors[application.pid] {
        case .frozen: throw NoAnswer()
        case .neverAnswers: ice.wait()
        default: break
        }
        return state.withLock { state in
            state.windows.filter { $0.pid == application.pid && $0.isReported }
                .map { AppWindow(id: $0.id, kind: $0.kind, frame: $0.frame) }
        }
    }

    func listedWindows() -> [ListedWindow]? {
        guard givesList else { return nil }
        if listTakes > 0 { Thread.sleep(forTimeInterval: listTakes) }
        return state.withLock { state in
            state.listReads += 1
            return state.windows
                .filter { $0.isListed && (state.listReads == 1 || !state.goesAwayAfterFirstList.contains($0.id)) }
                .map { ListedWindow(number: $0.id + 1000, pid: $0.pid, layer: $0.layer, alpha: $0.alpha, frame: $0.frame) }
        }
    }

    func frame(of window: Int) throws(NoAnswer) -> CGRect? {
        state.withLock { state in
            state.windows[window].looks += 1
            let looks = state.windows[window].looks
            switch behavior(of: state.windows[window]) {
            case .movesBack where looks > 1:
                state.windows[window].frame = state.windows[window].original
            case .movesBackLater:
                if let movedAt = state.windows[window].movedAt, .now - movedAt >= .milliseconds(20) {
                    state.windows[window].frame = state.windows[window].original
                }
            case .shrinksLater where looks == 2:
                state.windows[window].frame.size.width /= 2
                state.windows[window].frame.size.height /= 2
            default: break
            }
            return state.windows[window].isClosed ? nil : state.windows[window].frame
        }
    }

    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        let behavior = state.withLock { state in
            state.requests.append(.position(window, position))
            return self.behavior(of: state.windows[window])
        }
        if behavior == .stuckWhenMoved { ice.wait() }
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
            state.windows[window].frame.size = size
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
    frame: rect(5052, 1929, 1920, 1080), usable: rect(5052, 1959, 1920, 1050))
let desk = [center, right]

/// Almost entirely past the right edge of the desk.
let lost = rect(5051, 200, 800, 600)
let inView = rect(3500, 100, 900, 700)

func gather(_ arguments: [String] = [], on mac: FakeMac, limits: Limits? = nil) throws -> Report {
    var quick = Limits(Settings())
    quick.settle = .zero
    return Gather(try GatherOptions(arguments), limits: limits ?? quick, start: .now).run(on: mac)
}
