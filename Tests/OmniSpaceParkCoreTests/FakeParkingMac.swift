import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import TestAppCore

@testable import OmniSpaceParkCore
@testable import OmniSpaceParkMac

/// A Mac with invented displays, windows and time. It records everything that a test does to it.
@MainActor
final class FakeParkingMac: ParkingMac {
    enum Action: Equatable {
        case openWindows, closeWindows, create, remove
        case origins([UInt32: CGPoint])
        case position(Int, CGPoint)
        case size(Int, CGSize)
        case startApp(TestAppKind), quitApp, killApp, forget
    }

    struct Window {
        var pid: Int32
        var frame: CGRect
        var kind = AppWindow.Kind.ordinary
        var isListed = true
        /// False if its application leaves it out, as on another Space or after it was closed and kept.
        var isReported = true
    }

    nonisolated static let parkingID: UInt32 = 99

    var displays: [ConnectedDisplay]
    var windowsByNumber: [Int: Window] = [:]
    /// Front to back.
    var order: [Int] = []
    private(set) var actions: [Action] = [] { didSet { actionTimes.append(now) } }
    private(set) var actionTimes: [Duration] = []
    private(set) var messages: [String] = []

    var lockResult = LockResult.taken
    var applications = [notes, safari]
    var runningWindowManagers: [WindowManager] { applications.windowManagers }
    var gatherWindows: String? = "/tools/gather-windows"
    var missingDisplayParts: [String] = []
    var canNumberWindows = true
    var isTrusted = true
    var terminalName: String? = "Warp"
    var terminalPid: Int32? = 77
    var givesList = true

    // The saved positions
    var saved: Data?
    /// Real files instead of the invented ones.
    var folder: SavedFolder?
    private(set) var aside: [SetAsideFile] = []
    var setAside: Data? { aside.last?.data }
    var cannotRead = false
    var cannotList = false
    var afterFirstLook: (() -> Void)?
    /// Saves that succeed, and then no more.
    var savesLeft = Int.max
    var canDelete = true
    var canSetAside = true
    /// Runs after each save.
    var onSave: () -> Void = {}
    private(set) var saves: [Data] = []
    var savedPath: String { folder?.file ?? "/saved/positions.json" }
    var date = Date(timeIntervalSince1970: 1_800_000_000)
    /// What macOS says before and after a restart.
    static let start = "6F6B3A52-0000-4000-8000-000000000001"
    static let nextStart = "6F6B3A52-0000-4000-8000-000000000002"
    var macStart: String? = FakeParkingMac.start
    let pid: Int32 = 50
    /// Replaces the normal start of a process. Nil means that it has ended.
    var processStarts: [Int32: Int?] = [:]
    var hidesProcesses = false

    /// How long it slept in all.
    private(set) var slept = Duration.zero
    var awake: Duration { now - slept }
    private(set) var sleeps = 0
    private(set) var isAsleep = false
    var isScreenAsleep = false

    var now = Duration.zero
    var stopWasRequested = false
    var lastInput: Duration?
    var spaceChanges: [Duration] = []
    /// Applications that do not answer until a time.
    var frozenUntil: [Int32: Duration] = [:]
    /// Only requests to move these get no answer.
    var stuckWindows: Set<Int> = []
    /// These cannot be read either.
    var unreadableWindows: Set<Int> = []
    /// As long as `parktest` really waits for an answer.
    let requestTime = Settings().time(.parkingRequest)
    /// macOS accepts this size for the window and changes nothing, until the window has had another one.
    var ignoredSizes: [Int: CGSize] = [:]
    /// The application of the window never accepts these.
    var refusedSizes: [Int: CGSize] = [:]
    var onResize: (Int) -> Void = { _ in }
    /// Runs before the place of a window is read, and before the displays are.
    var onLook: (Int) -> Void = { _ in }
    var onReadings: () -> Void = {}
    /// Runs before an application says that it answers.
    var onAnswers: () -> Void = {}
    private var events: [(time: Duration, run: () -> Void)] = []
    private var unread: [DisplayReading] = []
    private var sharedKeys: Set<String> = []

    // What macOS does. Each can be replaced.
    var createdDisplay: ConnectedDisplay? = display(
        parkingID, "OmniSpaceWM Parking", CGRect(origin: CGPoint(x: 5052, y: 0), size: ParkingDisplay.size), vendor: ParkingDisplay.vendor,
        product: ParkingDisplay.product, serial: ParkingDisplay.serial)
    var onCreate: () -> Void = {}
    /// Nil refuses the change. The argument counts the calls from 1.
    var placing: (Int, [UInt32: CGPoint]) -> [UInt32: CGPoint]? = { _, origins in origins }
    var onRemove: () -> Void = {}
    /// Runs when an application is asked for its windows, before it answers.
    var onAsk: () -> Void = {}
    var removes = true
    /// Runs after a window was moved. The argument is its number.
    var onMove: (Int) -> Void = { _ in }
    var ignoresMoves: Set<Int> = []
    /// Windows on the parking display when it was removed, although their application would have moved them.
    private(set) var stranded: Set<Int> = []
    /// macOS 27 gives no place for a minimized window. Another version could.
    var givesPlaceOfMinimized = false
    /// Open windows for which macOS gives no place.
    var withoutPlace: Set<Int> = []
    /// Whether macOS gives no list at all for these.
    var withoutPlaceNorOwner = false
    var onSay: (String) -> Void = { _ in }
    var cannotListDisplays = false
    var lookTakes = Duration.zero
    /// Displays without a usable area, as when AppKit does not know them yet.
    var unknownToAppKit: Set<UInt32> = []

    // The test applications. Their windows have the numbers 701, 702 and so on.
    var missingTestApps: Set<TestAppKind> = []
    private(set) var testApp: TestAppStatus?
    private var testAppKind = TestAppKind.windows
    private var fightRules: FightRules?
    private(set) var starts = 0
    var savedPosition: CGRect?
    var savesPosition = true
    /// Starts, counted from 1, after which no window opens.
    var opensNothing: Set<Int> = []
    /// What macOS does with a remembered position.
    var restoring: (CGRect) -> CGRect = { $0 }
    /// Where the window shows first, by start. It is in its place once the application reports it.
    var showsFirstAt: [Int: CGRect] = [:]
    /// Whether macOS lists the window before the application reports it.
    var listsWindowEarly = true
    /// Where the window of the first start opens, instead of the requested place.
    var opensAt: CGRect?
    /// The number that the application prints, instead of the right one.
    var reportedWindow: Int?
    /// How much further from home each return of Test Fighter ends.
    var fighterMiss: CGFloat = 0
    var fighterPause = Settings().time(.testAppsPauseBeforeFightingBack)
    var fighterFightsBack = true
    /// Nil ignores the request to quit.
    var quitEnd: TestAppStatus.End? = .normal
    var canBeKilled = true
    var canForget = true

    init(displays: [ConnectedDisplay] = deskDisplays) {
        self.displays = displays
    }

    func at(_ time: Duration, _ run: @escaping () -> Void) { events.append((time, run)) }
    func after(_ time: Duration, _ run: @escaping () -> Void) { at(now + time, run) }

    enum News { case onTime, late, noWaking }

    /// macOS says that it will sleep. That comes some seconds later.
    func announceSleep() {
        sleeps += 1
        isAsleep = true
    }

    /// The end of a dark wake.
    func wake() { (isAsleep, isScreenAsleep) = (false, false) }

    /// Goes to sleep now. `onWaking` runs as soon as the clocks go on.
    func sleep(for time: Duration, news: News = .onTime, onWaking: () -> Void = {}) {
        if news != .late, !isAsleep { announceSleep() }
        now += time
        slept += time
        onWaking()
        switch news {
        case .onTime: isAsleep = false
        case .late: after(.milliseconds(300)) { [self] in sleeps += 1 }
        case .noWaking: break
        }
    }

    /// The same Mac after `parktest` was killed at this moment. macOS removes the parking display, and the test
    /// application has closed itself.
    func afterCrash() -> FakeParkingMac {
        let mac = FakeParkingMac(displays: displays.physical)
        mac.applications = applications
        mac.windowsByNumber = windowsByNumber.filter { $0.value.pid != pid && $0.value.pid != testApp?.pid }
        mac.order = order
        mac.saved = saved
        return mac
    }

    /// Announces the change, as macOS does.
    func change(_ id: UInt32, _ edit: (inout ConnectedDisplay) -> Void) {
        for index in displays.indices where displays[index].id == id { edit(&displays[index]) }
        unread.append(DisplayReading(time: now, displays: displays))
    }

    /// Announces that the display is gone.
    func unplug(_ id: UInt32) {
        displays.removeAll { $0.id == id }
        unread.append(DisplayReading(time: now, displays: displays))
    }

    func move(_ id: UInt32, to origin: CGPoint) { change(id) { $0.state.frame.origin = origin } }

    /// As the owner does in System Settings.
    func moveByHand(_ id: UInt32, to origin: CGPoint) {
        lastInput = awake
        move(id, to: origin)
    }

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

    /// Every request, so a repeated one counts again.
    var requestCount: Int {
        actions.count { if case .position = $0 { true } else if case .size = $0 { true } else { false } }
    }

    // MARK: ParkingMac

    func lock() -> LockResult { lockResult }

    func save(_ data: Data) -> SavedChange {
        guard savesLeft > 0 else { return .failed }
        if let change = folder?.save(data), change != .done { return change }
        savesLeft -= 1
        saved = data
        saves.append(data)
        onSave()
        return .done
    }

    func isSaved(_ data: Data) -> Bool { folder?.contains(data) ?? (saved == data) }

    func readSaved() throws(Unreadable) -> Data? {
        if cannotRead { throw Unreadable(reason: "macOS gave error 5") }
        defer { noteLook() }
        return if let folder { try folder.read() } else { saved }
    }

    /// Between the first look at the files and the second.
    private func noteLook() {
        let action = afterFirstLook
        afterFirstLook = nil
        action?()
    }

    func deleteSaved() -> SavedChange {
        guard canDelete else { return folder == nil && saved == nil ? .done : .failed }
        if let folder { return folder.delete() }
        saved = nil
        return .done
    }

    func setSavedAside() -> (change: SavedChange, path: String) {
        guard canSetAside else { return (.failed, savedPath) }
        if let folder { return folder.setAside(at: date) }
        aside.append(SetAsideFile(path: "/saved/unusable-\(aside.count + 1).json", data: saved))
        saved = nil
        return (.done, aside.last?.path ?? "")
    }

    func setAsideFiles() throws(Unreadable) -> [SetAsideFile] {
        if cannotList { throw Unreadable(reason: "macOS gave error 5") }
        defer { noteLook() }
        return if let folder { try folder.setAsideFiles() } else { aside }
    }

    func processStart(of pid: Int32) throws(NoAnswer) -> Int? {
        if hidesProcesses { throw NoAnswer() }
        return processStarts[pid] ?? 1000 + Int(pid)
    }

    func say(_ text: String) {
        messages.append(text)
        onSay(text)
    }

    func wait(_ duration: Duration) {
        // Sleep does not use up the time.
        let endAwake = awake + duration
        var end: Duration { endAwake + slept }
        while let next = events.indices.filter({ events[$0].time <= end }).min(by: { events[$0].time < events[$1].time }) {
            let event = events.remove(at: next)
            now = max(now, event.time)
            event.run()
        }
        now = max(now, end)
    }

    func readings() -> [DisplayReading] {
        defer { unread = [] }
        onReadings()
        now += lookTakes
        // The same steps as for the real displays.
        return (unread + [DisplayReading(time: now, displays: cannotListDisplays ? nil : displays)]).map { reading in
            sharedKeys.formUnion(reading.displays?.sharedKeys ?? [])
            return DisplayReading(time: reading.time, displays: reading.displays?.tellingApart(sharedKeys))
        }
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
        if let parking = displays.first(where: \.hasParkingNumbers) {
            stranded = Set(windowsByNumber.filter { number, window in
                let isFrozen = frozenUntil[window.pid].map { now < $0 } ?? false
                return parking.frame.covers(window.frame) && !ignoresMoves.contains(number)
                    && !stuckWindows.contains(number) && !isFrozen
            }.keys)
        }
        if removes { displays.removeAll { $0.id == Self.parkingID || $0.hasParkingNumbers } }
        onRemove()
    }

    func openOwnWindows(at frames: [CGRect]) -> [Int] {
        actions.append(.openWindows)
        for (index, frame) in frames.enumerated() { add(500 + index, app(pid, "parktest"), frame) }
        return frames.indices.map { 500 + $0 }
    }

    func closeOwnWindows() { actions.append(.closeWindows) }

    func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        try checkAnswer(application.pid)
        onAsk()
        if unreadableWindows.contains(where: { windowsByNumber[$0]?.pid == application.pid }) { try giveNoAnswer() }
        return order.compactMap { number in
            guard let window = windowsByNumber[number], window.pid == application.pid, window.isReported else { return nil }
            return AppWindow(id: number, kind: window.kind, frame: window.frame)
        }
    }

    func window(_ number: Int, of application: Application) throws(NoAnswer) -> AppWindow? {
        try checkAnswer(application.pid)
        onAsk()
        guard let window = windowsByNumber[number], window.pid == application.pid, window.isReported else { return nil }
        if unreadableWindows.contains(number) { try giveNoAnswer() }
        return AppWindow(id: number, kind: window.kind, frame: window.frame)
    }

    func answers(_ pid: Int32) -> Bool {
        onAnswers()
        return (try? checkAnswer(pid)) != nil
    }

    private func giveNoAnswer() throws(NoAnswer) {
        now += requestTime
        throw NoAnswer()
    }

    func listedWindows() -> [ListedWindow]? {
        guard givesList else { return nil }
        return order.compactMap { number in
            guard let window = windowsByNumber[number], window.isListed else { return nil }
            return ListedWindow(number: number, pid: window.pid, layer: 0, alpha: 1, frame: window.frame)
        }
    }

    /// None for a minimized window, as seen on macOS 27, unless `givesPlaceOfMinimized` is set.
    func frame(of window: Int) -> CGRect? {
        onLook(window)
        if withoutPlace.contains(window) { return nil }
        return windowsByNumber[window].flatMap { $0.kind == .minimized && !givesPlaceOfMinimized ? nil : $0.frame }
    }

    func owner(of window: Int) throws(NoAnswer) -> Int32? {
        if withoutPlaceNorOwner, withoutPlace.contains(window) { throw NoAnswer() }
        return windowsByNumber[window]?.pid
    }

    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        actions.append(.position(window, position))
        try checkAnswer(windowsByNumber[window]?.pid)
        if stuckWindows.contains(window) { try giveNoAnswer() }
        if !ignoresMoves.contains(window) { windowsByNumber[window]?.frame.origin = position }
        onMove(window)
        testAppNotices(window)
    }

    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        actions.append(.size(window, size))
        try checkAnswer(windowsByNumber[window]?.pid)
        if refusedSizes[window] == size { return }
        if ignoredSizes[window] == size { return }
        ignoredSizes[window] = nil
        windowsByNumber[window]?.frame.size = size
        onResize(window)
    }

    func hasTestApp(_ kind: TestAppKind) -> Bool { !missingTestApps.contains(kind) }

    func startTestApp(_ kind: TestAppKind, _ arguments: [String]) -> Bool {
        actions.append(.startApp(kind))
        guard let options = try? Options(kind: kind, arguments: arguments, longestRun: 4200) else { return false }
        starts += 1
        let start = starts
        testAppKind = kind
        testApp = TestAppStatus(pid: Int32(900 + start))
        let isOpening = { [self] in starts == start && testApp?.end == nil && !opensNothing.contains(start) }
        var frame = options.frame
        after(.milliseconds(100)) { [self] in
            guard isOpening() else { return }
            if start == 1, let opensAt { frame = opensAt }
            if kind == .reopener {
                testApp?.output += savedPosition == nil
                    ? "no position is remembered\n" : "asked for the remembered position\n"
                frame = savedPosition.map(restoring) ?? frame
            }
            add(
                700 + start, app(Int32(900 + start), kind.name), showsFirstAt[start] ?? frame,
                listed: listsWindowEarly)
        }
        after(.milliseconds(600)) { [self] in
            guard isOpening() else { return }
            windowsByNumber[700 + start]?.frame = frame
            windowsByNumber[700 + start]?.isListed = true
            if kind == .fighter { fightRules = FightRules(home: frame) }
            testApp?.output += "opened pid=\(900 + start) window=\(reportedWindow ?? 700 + start) frame=0,0,0,0 state=normal\n"
        }
        return true
    }

    private func testAppNotices(_ window: Int) {
        guard window == 700 + starts, fighterFightsBack, let frame = windowsByNumber[window]?.frame,
            fightRules?.shouldReturn(from: frame) == true
        else { return }
        let goBack = { [self] in
            guard testApp?.end == nil, let home = fightRules?.home else { return }
            let landing = home.offsetBy(dx: fighterMiss * CGFloat((fightRules?.count ?? 0) + 1), dy: 0)
            windowsByNumber[window]?.frame = landing
            fightRules?.returned(to: landing)
            testApp?.output += "moved back \(fightRules?.count ?? 0)\n"
        }
        if fighterPause == .zero { goBack() } else { after(fighterPause, goBack) }
    }

    func endTestApp(_ end: TestAppStatus.End) {
        if testAppKind == .reopener, savesPosition { savedPosition = windowsByNumber[700 + starts]?.frame ?? savedPosition }
        windowsByNumber[700 + starts] = nil
        testApp?.end = end
    }

    func quitTestApp() {
        actions.append(.quitApp)
        after(.milliseconds(100)) { [self] in
            if let quitEnd, testApp?.end == nil { endTestApp(quitEnd) }
        }
    }

    func killTestApp() {
        actions.append(.killApp)
        if canBeKilled { endTestApp(.other) }
    }

    func forgetSavedPosition() -> Bool {
        actions.append(.forget)
        if canForget { savedPosition = nil }
        return savedPosition == nil
    }

    private func checkAnswer(_ pid: Int32?) throws(NoAnswer) {
        guard let pid, let end = frozenUntil[pid], now < end else { return }
        try giveNoAnswer()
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
