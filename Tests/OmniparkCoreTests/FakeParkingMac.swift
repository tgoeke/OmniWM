import CoreGraphics

@testable import OmniparkCore

/// A Mac with invented displays, windows and time. It records everything that a test does to it.
@MainActor
final class FakeParkingMac: ParkingMac {
    enum Action: Equatable {
        case openWindows, closeWindows, create, remove
        case origins([UInt32: CGPoint])
        case position(Int, CGPoint)
        case size(Int, CGSize)
    }

    struct Window {
        var pid: Int32
        var frame: CGRect
        var kind = AppWindow.Kind.ordinary
        var isListed = true
    }

    nonisolated static let parkingID: UInt32 = 99

    var displays: [ConnectedDisplay]
    var windowsByNumber: [Int: Window] = [:]
    /// Front to back.
    var order: [Int] = []
    private(set) var actions: [Action] = []
    private(set) var messages: [String] = []

    var lockResult = LockResult.taken
    var applications = [notes, safari]
    var gatherWindows: String? = "/tools/gather-windows"
    var missingDisplayParts: [String] = []
    var canNumberWindows = true
    var isTrusted = true
    var terminalName: String? = "Warp"
    var givesList = true

    var now = Duration.zero
    var stopWasRequested = false
    /// Applications that do not answer until a time.
    var frozenUntil: [Int32: Duration] = [:]
    private var events: [(time: Duration, run: () -> Void)] = []
    private var unread: [DisplayReading] = []

    // What macOS does. Each can be replaced.
    var createdDisplay: ConnectedDisplay? = display(
        parkingID, "OmniWM Parking", rect(5052, 0, 1920, 1080), vendor: ParkingDisplay.vendor,
        product: ParkingDisplay.product, serial: ParkingDisplay.serial)
    var onCreate: () -> Void = {}
    /// Nil refuses the change. The argument counts the calls from 1.
    var placing: (Int, [UInt32: CGPoint]) -> [UInt32: CGPoint]? = { _, origins in origins }
    var onRemove: () -> Void = {}
    var removes = true
    /// Runs after a window was moved. The argument is its number.
    var onMove: (Int) -> Void = { _ in }
    var ignoresMoves: Set<Int> = []
    var cannotListDisplays = false
    /// Displays without a usable area, as when AppKit does not know them yet.
    var unknownToAppKit: Set<UInt32> = []

    init(displays: [ConnectedDisplay] = deskDisplays) {
        self.displays = displays
    }

    func at(_ time: Duration, _ run: @escaping () -> Void) { events.append((time, run)) }
    func after(_ time: Duration, _ run: @escaping () -> Void) { at(now + time, run) }

    /// Announces the change, as macOS does.
    func change(_ id: UInt32, _ edit: (inout ConnectedDisplay) -> Void) {
        for index in displays.indices where displays[index].id == id { edit(&displays[index]) }
        unread.append(DisplayReading(time: now, displays: displays))
    }

    func move(_ id: UInt32, to origin: CGPoint) { change(id) { $0.state.frame.origin = origin } }

    /// macOS does not say which resolution is in use.
    func hideMode(_ id: UInt32) {
        change(id) {
            $0.hasMode = false
            $0.state.pixels = .zero
            $0.state.refreshRate = 0
        }
    }

    func add(_ number: Int, _ application: Application, _ frame: CGRect, kind: AppWindow.Kind = .ordinary, listed: Bool = true) {
        windowsByNumber[number] = Window(pid: application.pid, frame: frame, kind: kind, isListed: listed)
        order.append(number)
    }

    var creations: Int { actions.count { $0 == .create } }
    var origins: [[UInt32: CGPoint]] {
        actions.compactMap { if case .origins(let origins) = $0 { origins } else { nil } }
    }
    var movedWindows: Set<Int> {
        Set(actions.compactMap { if case .position(let number, _) = $0 { number } else { nil } })
    }

    // MARK: ParkingMac

    func lock() -> LockResult { lockResult }
    func say(_ text: String) { messages.append(text) }

    func wait(_ duration: Duration) {
        let end = now + duration
        while let next = events.indices.filter({ events[$0].time <= end }).min(by: { events[$0].time < events[$1].time }) {
            let event = events.remove(at: next)
            now = max(now, event.time)
            event.run()
        }
        now = end
    }

    func readings() -> [DisplayReading] {
        defer { unread = [] }
        return unread + [DisplayReading(time: now, displays: cannotListDisplays ? nil : displays)]
    }

    func usableArea(of display: UInt32) -> CGRect? {
        guard !unknownToAppKit.contains(display) else { return nil }
        return displays.first { $0.id == display }.map { $0.frame.divided(atDistance: 30, from: .minYEdge).remainder }
    }

    func createParkingDisplay() -> UInt32? {
        actions.append(.create)
        guard let createdDisplay else { return nil }
        displays.append(createdDisplay)
        onCreate()
        return createdDisplay.id
    }

    func setOrigins(_ origins: [UInt32: CGPoint]) -> Bool {
        actions.append(.origins(origins))
        guard let places = placing(self.origins.count, origins) else { return false }
        for (id, origin) in places { move(id, to: origin) }
        return true
    }

    func removeParkingDisplay() {
        actions.append(.remove)
        if removes { displays.removeAll { $0.id == Self.parkingID } }
        onRemove()
    }

    func openOwnWindows(at frames: [CGRect]) -> [Int] {
        actions.append(.openWindows)
        for (index, frame) in frames.enumerated() { add(500 + index, app(0, "parktest"), frame) }
        return frames.indices.map { 500 + $0 }
    }

    func closeOwnWindows() { actions.append(.closeWindows) }

    func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        try checkAnswer(application.pid)
        return order.compactMap { number in
            guard let window = windowsByNumber[number], window.pid == application.pid else { return nil }
            return AppWindow(id: number, kind: window.kind, frame: window.frame)
        }
    }

    func listedWindows() -> [ListedWindow]? {
        guard givesList else { return nil }
        return order.compactMap { number in
            guard let window = windowsByNumber[number], window.isListed else { return nil }
            return ListedWindow(number: number, pid: window.pid, layer: 0, alpha: 1, frame: window.frame)
        }
    }

    func frame(of window: Int) -> CGRect? { windowsByNumber[window]?.frame }

    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        actions.append(.position(window, position))
        try checkAnswer(windowsByNumber[window]?.pid)
        if !ignoresMoves.contains(window) { windowsByNumber[window]?.frame.origin = position }
        onMove(window)
    }

    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        actions.append(.size(window, size))
        try checkAnswer(windowsByNumber[window]?.pid)
        windowsByNumber[window]?.frame.size = size
    }

    private func checkAnswer(_ pid: Int32?) throws(NoAnswer) {
        guard let pid, let end = frozenUntil[pid], now < end else { return }
        now += .seconds(1)
        throw NoAnswer()
    }
}

func display(
    _ id: UInt32, _ name: String, _ frame: CGRect, scale: Double = 1, refresh: Double = 60, main: Bool = false,
    mirror: Bool = false, vendor: UInt32 = 1, product: UInt32 = 1, serial: UInt32 = 1
) -> ConnectedDisplay {
    ConnectedDisplay(
        id: id, key: "key \(id)", name: name, vendor: vendor, product: product, serial: serial, isMain: main,
        state: ConnectedDisplay.State(
            frame: frame, pixels: CGSize(width: frame.width * scale, height: frame.height * scale),
            refreshRate: refresh, isMirror: mirror))
}

/// The four displays of the desk in tested-configurations.md.
let deskDisplays = [
    display(1, "PA32QCV", rect(0, 0, 3360, 1890), scale: 2, main: true),
    display(2, "TYPE-C", rect(0, -1890, 3360, 1890), scale: 2),
    display(3, "U32J59x", rect(-2160, -1890, 2160, 3840)),
    display(4, "LG Ultra HD", rect(3360, -1079, 1692, 3008), scale: 2),
]
let parkingCorner = CGPoint(x: 5052, y: 1929)
