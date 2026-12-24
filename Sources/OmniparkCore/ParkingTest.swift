import CoreGraphics
import TestAppCore

public struct ParkingLimits: Sendable {
    public var hidden = Duration.seconds(20)
    /// The displays have settled when nothing has changed for this long.
    var quiet = Duration.seconds(1)
    var appearing = Duration.seconds(10)
    /// The first removal of a virtual display can be slow.
    var leaving = Duration.seconds(15)
    /// For macOS to return physical displays by itself.
    var goingBack = Duration.seconds(5)
    /// For a window to arrive after a move.
    var arriving = Duration.seconds(1)
    /// For applications that do not answer when their windows must return.
    var returning = Duration.seconds(10)
    var pause = Duration.milliseconds(50)

    // For the test applications
    var fightMoves = 10
    var fightTime = Duration.seconds(10)
    /// Short, because the moves of a fight are timed.
    var look = Duration.milliseconds(20)
    var opening = Duration.seconds(10)
    var quitting = Duration.seconds(5)
    var closing = Duration.seconds(2)
    /// How long a window is watched before its application quits, and after it opened again.
    var resting = Duration.seconds(1)

    public init() {}
}

/// Why a test ended early.
enum Stop: Error, Equatable {
    case requested
    /// Because of the parking display, and `--put-back` was not given.
    case displaysMoved
    case putBackFailed
    /// By somebody else.
    case displaysChanged
    case displaysUnsteady
    case notCreated, neverAppeared, wrongNumbers
    case notPlaced
    case misplaced(CGRect)
    case mirrored
    case parkingDisplayChanged
    case windowNotOpened(display: String)
    case noAnswer(application: String)
    case appNotOpened(application: String)
    case windowClosed(application: String)
    case notHidden(application: String)
    case didNotQuit(application: String)
    case didNotReopen(application: String)
}

struct TestedWindow: Sendable {
    let window: ChosenWindow
    /// The physical display that shows most of it.
    let home: ConnectedDisplay
    /// Once this is set, the window must be returned.
    var parkedAt: CGPoint?
    var hiddenSince: Duration?
    var hiddenUntil: Duration?
    /// The largest distance from `parkedAt`, in points.
    var drift: CGFloat = 0
    /// Physical displays that showed a part of it while it was hidden.
    var seenOn: Set<String> = []
    var wasClosed = false
    /// Where it must return to. Differs from the original place only if its display changed.
    var target: CGRect
    /// Whether its application carried out the request to go to `target`.
    var wasGivenBack = false
    var final: CGRect?
    var hasReturned = false
}

/// One run of any command but `plan`. Whatever happens after the start, `run` ends by returning the
/// windows or closing the test application, removing the display and comparing, in that order.
@MainActor
public final class ParkingTest {
    private enum Trial {
        case own
        case apps([String])
        case testApp(TestAppKind)
    }

    let mac: any ParkingMac
    let limits: ParkingLimits
    private let trial: Trial
    /// Turned off for good at the first change that may be the owner's.
    private var mayPutBack: Bool

    private var watch = DisplayWatch(start: [])
    /// How the physical displays should be: as at the start, or as somebody else changed them.
    private var expected: Arrangement = [:]
    private var somebodyChangedDisplays = false
    private var lastChange: Duration?
    private(set) var last: [ConnectedDisplay] = []
    /// False if macOS could not list the displays at the last look.
    private var isCurrent = true
    /// Set while a change to the physical displays is taken as a result of our own display.
    private var step: DisplayStep?
    private var wasCreated = false
    private var parkingID: UInt32?
    private(set) var parking: ConnectedDisplay?
    private var isCleaningUp = false
    private var windows: [TestedWindow] = []
    var appTrial: AppTrial?
    private(set) var testWindow: ChosenWindow?

    /// Nil for a command that starts no test.
    public init?(_ command: ParkingCommand, on mac: any ParkingMac, limits: ParkingLimits = ParkingLimits()) {
        switch command {
        case .plan: return nil
        case .own(let putBack): (trial, mayPutBack) = (.own, putBack)
        case .apps(let names, let putBack): (trial, mayPutBack) = (.apps(names), putBack)
        case .fightsBack(let putBack): (trial, mayPutBack) = (.testApp(.fighter), putBack)
        case .reopens(let putBack): (trial, mayPutBack) = (.testApp(.reopener), putBack)
        }
        self.mac = mac
        self.limits = limits
    }

    public func run() -> ParkingReport {
        var problems = reasonsNotToStart()
        guard problems.isEmpty else { return .refused(problems) }

        let displays = mac.readings().last?.displays ?? []
        if let problem = String.problem(with: displays) { return .refused([problem]) }
        guard let place = ParkingPlace(beside: displays) else { return .refused([.noPlace]) }
        last = displays
        watch = DisplayWatch(start: displays)
        expected = displays.arrangement

        var chosen: [ChosenWindow] = []
        if case .apps(let appNames) = trial {
            let choice = AppChoice(appNames, on: mac, displays: displays)
            problems = choice.problems
            chosen = choice.windows
        }
        guard problems.isEmpty else { return .refused(problems) }
        if case .testApp(let kind) = trial {
            if kind == .reopener, !mac.forgetSavedPosition() {
                return .refused(["The position that \(kind.name) saved before could not be deleted."])
            }
            appTrial = AppTrial(kind: kind)
        }

        var stop: Stop?
        do throws(Stop) {
            switch trial {
            case .own: chosen = try openWindows(on: displays)
            case .apps: break
            case .testApp(let kind): testWindow = try openTestApp(kind, on: displays)
            }
            windows = chosen.map { TestedWindow(window: $0, home: home(of: $0.frame, among: displays), target: $0.frame) }
            try addDisplay(at: place)
            switch (trial, testWindow) {
            case (.testApp(.fighter), let window?): try fight(window, at: place)
            case (.testApp, let window?): try reopen(window, at: place)
            default:
                try hideWindows(at: place)
                try hold(at: place)
            }
        } catch {
            stop = error
        }

        isCleaningUp = true
        returnWindows()
        closeTestApp()
        let isGone = removeDisplay()
        let end = observe().physical
        checkReturns(on: end)
        mac.closeOwnWindows()

        return ParkingReport(
            ParkingResults(
                stop: stop, windows: windows, areOwnWindows: isOwn, appTrial: appTrial, start: displays, end: end,
                notCompared: (isCurrent ? end.filter { !$0.hasMode } : displays).map(\.name),
                shifts: watch.shifts, isGone: isGone, parking: parking,
                gatherWindows: mac.gatherWindows ?? "gather-windows", ended: mac.now))
    }

    private var isOwn: Bool { if case .own = trial { true } else { false } }

    // MARK: Before the test

    private func reasonsNotToStart() -> [String] {
        switch mac.lock() {
        case .taken: break
        case .busy: return ["Another parktest is running. Wait until it has ended."]
        case .failed: return ["The lock file that keeps two tests apart could not be opened."]
        }
        var reasons: [String] = []
        if mac.applications.contains(where: \.isOmniWM) {
            reasons.append("OmniWM is running, and it would move the windows. Quit OmniWM first.")
        }
        if mac.gatherWindows == nil {
            reasons.append("gather-windows was not found beside parktest. It is needed if a window does not return.")
        }
        let missing = mac.missingDisplayParts
        if !missing.isEmpty {
            reasons.append("This version of macOS cannot create the display. Missing: \(missing.joined(separator: ", ")).")
        }
        if case .testApp(let kind) = trial {
            if !mac.hasTestApp(kind) {
                reasons.append("\(kind.name) was not found. Build it with make apps.")
            }
            if mac.applications.contains(where: { $0.bundleID == kind.bundleID }) {
                reasons.append("\(kind.name) is already running. Close it first.")
            }
        }
        if !isOwn {
            if !mac.canNumberWindows {
                reasons.append("This version of macOS does not give the numbers of windows (_AXUIElementGetWindow).")
            }
            if !mac.isTrusted {
                reasons.append(
                    "\(mac.terminalName ?? "The application that runs this command") needs the Accessibility "
                        + "permission to move windows. Turn it on in System Settings > Privacy & Security > "
                        + "Accessibility, then run the command again.")
            }
        }
        return reasons
    }

    private func openWindows(on displays: [ConnectedDisplay]) throws(Stop) -> [ChosenWindow] {
        let homes = displays.filter { !$0.state.isMirror }
        let numbers = mac.openOwnWindows(
            at: homes.map(startingPlace))
        // Lets the windows appear completely first.
        mac.wait(.milliseconds(500))
        var opened: [ChosenWindow] = []
        for (index, home) in homes.enumerated() {
            guard index < numbers.count, let frame = mac.frame(of: numbers[index]), home.frame.contains(frame)
            else { throw .windowNotOpened(display: home.name) }
            opened.append(ChosenWindow(number: numbers[index], application: "parktest", frame: frame))
        }
        return opened
    }

    /// In the middle of the display.
    func startingPlace(on display: ConnectedDisplay) -> CGRect {
        let size = CGSize(width: 480, height: 320)
        let area = mac.usableArea(of: display.id) ?? display.frame
        let corner = CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        return CGRect(origin: CGPoint(x: corner.x.rounded(), y: corner.y.rounded()), size: size)
    }

    private func home(of frame: CGRect, among displays: [ConnectedDisplay]) -> ConnectedDisplay {
        // There is at least one display, because the parking display has a place beside one.
        displays.showingMost(of: frame) ?? displays[0]
    }

    // MARK: Displays

    /// Notes every change since the last look, and returns the displays as they are now.
    @discardableResult
    func observe() -> [ConnectedDisplay] {
        let readings = mac.readings()
        var isChanged = false
        for reading in readings {
            guard let displays = reading.displays?.map({ $0.completed(from: last) }) else { continue }
            watch.note(displays, at: reading.time, during: step)
            if step == nil, displays.physical.arrangement != expected { isChanged = true }
            last = displays
        }
        isCurrent = readings.last?.displays != nil
        if isChanged { acceptChange(last) }
        return last
    }

    /// More of the same change can follow at any time, so no physical position is set from now on.
    private func acceptChange(_ displays: [ConnectedDisplay]) {
        expected = displays.physical.arrangement
        somebodyChangedDisplays = true
        lastChange = mac.now
        mayPutBack = false
    }

    /// Whether the displays became quiet in time, in the state that `isDone` describes.
    private func settle(
        within limit: Duration, until isDone: ([ConnectedDisplay]) -> Bool = { _ in true }
    ) throws(Stop) -> Bool {
        let end = mac.now + limit
        var earlier = observe()
        var quietSince = mac.now
        while !isCurrent || !isDone(earlier) || mac.now - quietSince < limits.quiet {
            if !isCleaningUp, mac.stopWasRequested { throw .requested }
            guard mac.now < end else { return false }
            mac.wait(limits.pause)
            let displays = observe()
            if !isCurrent || displays.arrangement != earlier.arrangement { quietSince = mac.now }
            earlier = displays
        }
        return true
    }

    private func addDisplay(at place: ParkingPlace) throws(Stop) {
        observe()
        if somebodyChangedDisplays { throw .displaysChanged }
        if mac.stopWasRequested { throw .requested }

        mac.say("Adding the parking display. The screens may blink.")
        step = .adding
        wasCreated = true
        guard let id = mac.createParkingDisplay() else { throw .notCreated }
        parkingID = id
        guard try settle(within: limits.appearing, until: { $0.contains { $0.id == id } }) else {
            throw observe().contains { $0.id == id } ? .displaysUnsteady : .neverAppeared
        }
        guard let created = parkingDisplay(in: observe()), created.hasParkingNumbers,
            created.serial == ParkingDisplay.serial
        else { throw .wrongNumbers }

        // A display that moved is returned in the same change that places ours.
        var origins = try originsToPutBack()
        step = .placing
        origins[id] = place.frame.origin
        try apply(origins, orElse: .notPlaced)

        origins = try originsToPutBack()
        if !origins.isEmpty {
            origins[id] = place.frame.origin
            try apply(origins, orElse: .putBackFailed)
        }
        let displays = observe()
        guard displays.physical.arrangement == expected else { throw .putBackFailed }
        guard let parking = parkingDisplay(in: displays) else { throw .parkingDisplayChanged }
        self.parking = parking
        guard parking.frame == place.frame else { throw .misplaced(parking.frame) }
        guard !parking.state.isMirror else { throw .mirrored }
        step = nil
    }

    private func apply(
        _ origins: [UInt32: CGPoint], orElse refusal: Stop, until isDone: ([ConnectedDisplay]) -> Bool = { _ in true }
    ) throws(Stop) {
        let asked = watch.open(among: origins.keys)
        guard mac.setOrigins(origins) else { throw refusal }
        defer { watch.notePutBack(asked) }
        guard try settle(within: limits.appearing, until: isDone) else { throw .displaysUnsteady }
    }

    private func parkingDisplay(in displays: [ConnectedDisplay]) -> ConnectedDisplay? {
        displays.first { $0.id == parkingID }
    }

    /// Empty if every physical display is in its place.
    private func originsToPutBack() throws(Stop) -> [UInt32: CGPoint] {
        let physical = observe().physical
        guard physical.arrangement.isOnlyMoved(from: expected) else {
            // It is not certain any more which of the changes came from the owner.
            acceptChange(physical)
            throw .displaysChanged
        }
        if !mayPutBack, !watch.shifts.isEmpty { throw .displaysMoved }
        return physical.arrangement == expected ? [:] : origins(for: physical)
    }

    /// Setting the position of a mirror would end the mirroring.
    private func origins(for physical: [ConnectedDisplay]) -> [UInt32: CGPoint] {
        var origins: [UInt32: CGPoint] = [:]
        for display in physical where !display.state.isMirror {
            origins[display.id] = expected[display.key]?.frame.origin
        }
        return origins
    }

    /// Whether the parking display is gone.
    private func removeDisplay() -> Bool {
        guard wasCreated else { return true }
        // Without a step of our own, a change until now was made by somebody else.
        observe()
        step = .removing
        mac.removeParkingDisplay()
        func isGone(_ displays: [ConnectedDisplay]) -> Bool {
            !displays.contains { $0.hasParkingNumbers || $0.id == parkingID }
        }
        _ = try? settle(within: limits.leaving) { isGone($0) && $0.physical.allSatisfy(\.hasMode) }
        let physical = observe().physical
        if physical.arrangement != expected {
            if mayPutBack, physical.arrangement.isOnlyMoved(from: expected) {
                try? apply(origins(for: physical), orElse: .putBackFailed) { $0.physical.arrangement == expected }
            } else {
                _ = try? settle(within: limits.goingBack) { $0.physical.arrangement == expected }
            }
        }
        return isGone(observe())
    }

    // MARK: Windows

    func checkOnce(at place: ParkingPlace) throws(Stop) {
        if mac.stopWasRequested { throw .requested }
        let displays = observe()
        if somebodyChangedDisplays { throw .displaysChanged }
        guard let parking = parkingDisplay(in: displays), parking.frame == place.frame
        else { throw .parkingDisplayChanged }
        self.parking = parking
        for index in windows.indices where windows[index].hiddenSince != nil { measure(index, displays.physical) }
    }

    private func measure(_ index: Int, _ physical: [ConnectedDisplay]) {
        guard !windows[index].wasClosed else { return }
        guard let frame = mac.frame(of: windows[index].window.number), let place = windows[index].parkedAt else {
            windows[index].wasClosed = true
            return
        }
        windows[index].hiddenUntil = mac.now
        windows[index].drift = max(
            windows[index].drift, frame.distance(from: CGRect(origin: place, size: frame.size)))
        for display in physical where display.frame.covers(frame) { windows[index].seenOn.insert(display.name) }
    }

    /// Where the top left corner of a hidden window goes.
    func parkingCorner(at place: ParkingPlace) -> CGPoint {
        // Without an answer from macOS, this leaves room for a menu bar.
        let usable = parkingID.flatMap(mac.usableArea)
            ?? place.frame.divided(atDistance: 50, from: .minYEdge).remainder
        return place.frame.contains(usable.origin) ? usable.origin : place.frame.origin
    }

    private func hideWindows(at place: ParkingPlace) throws(Stop) {
        mac.say(
            "Hiding \(windows.count == 1 ? "1 window" : "\(windows.count) windows") for "
                + "\(limits.hidden.components.seconds) seconds. Press Ctrl-C to stop.")
        let corner = parkingCorner(at: place)
        for index in windows.indices {
            try checkOnce(at: place)
            let offset = CGFloat(index % 20) * Placement.offset
            let target = CGPoint(x: corner.x + offset, y: corner.y + offset)
            let number = windows[index].window.number
            windows[index].parkedAt = target
            do { try mac.setPosition(target, of: number) } catch {
                throw .noAnswer(application: windows[index].window.application)
            }
            _ = wait(for: number) { $0.distance(from: CGRect(origin: target, size: $0.size)) <= 1 }
            windows[index].hiddenSince = mac.now
        }
    }

    private func hold(at place: ParkingPlace) throws(Stop) {
        let end = mac.now + limits.hidden
        while mac.now < end {
            try checkOnce(at: place)
            mac.wait(limits.pause)
        }
        try checkOnce(at: place)
    }

    private func wait(for window: Int, until isDone: (CGRect) -> Bool) -> Bool {
        let end = mac.now + limits.arriving
        while true {
            guard let frame = mac.frame(of: window) else { return false }
            if isDone(frame) { return true }
            guard mac.now < end else { return false }
            mac.wait(limits.pause)
        }
    }

    /// Also returns a window whose application did not answer, because it may still carry out the
    /// request to hide it later. The displays can keep changing meanwhile, and the places with them.
    private func returnWindows() {
        let moved = movedWindows
        guard !moved.isEmpty else { return }
        let end = mac.now + limits.returning
        var isDone = false
        while !isDone {
            chooseTargets(for: moved, on: observe().physical)
            for index in moved where !windows[index].wasGivenBack { giveBack(index) }
            mac.wait(.milliseconds(200))
            observe()
            guard isReturnComplete(moved) || mac.now >= end else { continue }

            // Some applications change their windows a moment later.
            mac.wait(.milliseconds(400))
            chooseTargets(for: moved, on: observe().physical)
            for index in moved {
                let frame = mac.frame(of: windows[index].window.number)
                let isInPlace = frame?.isWithinOnePoint(of: windows[index].target) ?? true
                if !isInPlace { giveBack(index) }
            }
            observe()
            isDone = isReturnComplete(moved) || mac.now >= end
        }
    }

    private var movedWindows: [Int] { windows.indices.filter { windows[$0].parkedAt != nil } }

    private func isReturnComplete(_ moved: [Int]) -> Bool {
        let isQuiet = lastChange.map { mac.now - $0 >= limits.quiet } ?? true
        return isQuiet && moved.allSatisfy { windows[$0].wasGivenBack }
    }

    /// A window follows its display if somebody moved that, and goes to the main display if its
    /// place is gone.
    private func chooseTargets(for moved: [Int], on physical: [ConnectedDisplay]) {
        let visible = mac.usableDisplays(physical)
        guard let main = visible.target else { return }
        var placement = Placement(area: main.usable)
        for index in moved {
            let original = windows[index].window.frame
            let home = windows[index].home
            // Taken for every window, so that it does not depend on what happened to the others.
            var target = placement.place(original.size)
            if let now = physical.first(where: { $0.key == home.key }) {
                let place = original.offsetBy(dx: now.frame.minX - home.frame.minX, dy: now.frame.minY - home.frame.minY)
                if now.state == home.state || visible.reach(place) { target = place }
            }
            guard target != windows[index].target else { continue }
            windows[index].target = target
            windows[index].wasGivenBack = false
        }
    }

    private func giveBack(_ index: Int) {
        let number = windows[index].window.number
        let target = windows[index].target
        do {
            try mac.setPosition(target.origin, of: number)
            if !wait(for: number, until: { $0.isWithinOnePoint(of: target) }), mac.frame(of: number) != nil {
                // The size can change on the way to a display with another scale.
                try mac.setSize(target.size, of: number)
                try mac.setPosition(target.origin, of: number)
                _ = wait(for: number) { $0.isWithinOnePoint(of: target) }
            }
            windows[index].wasGivenBack = true
        } catch {
            windows[index].wasGivenBack = false
        }
    }

    /// Measures the windows on the displays as they are at the end. A window that is in the right
    /// place for an earlier arrangement, or that no display shows, has not returned.
    private func checkReturns(on physical: [ConnectedDisplay]) {
        chooseTargets(for: movedWindows, on: physical)
        for index in windows.indices {
            guard let final = mac.frame(of: windows[index].window.number) else {
                windows[index].wasClosed = true
                continue
            }
            windows[index].final = final
            let home = physical.filter { $0.key == windows[index].home.key }
            windows[index].hasReturned =
                final.isWithinOnePoint(of: windows[index].target) && mac.usableDisplays(physical).reach(final)
                || final.isWithinOnePoint(of: windows[index].window.frame) && mac.usableDisplays(home).reach(final)
        }
    }
}
