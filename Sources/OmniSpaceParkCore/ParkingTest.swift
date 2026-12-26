import CoreGraphics
import OmniSpaceParkSettings
import TestAppCore

/// The settings of the group `parking`, which says what each one is for.
struct ParkingLimits: Sendable {
    var hidden: Duration
    let quiet: Duration
    let appearing: Duration
    let leaving: Duration
    let goingBack: Duration
    let arriving: Duration
    let returning: Duration
    let movingLate: Duration
    let selfMoves: Int
    let ownWindows: Duration
    let pause: Duration
    let returnPause: Duration
    let request: Duration
    let lastLookPause: Duration

    // After sleep
    let steady: Duration
    let missing: Duration
    let waking: Duration

    // For the test applications
    let fightMoves: Int
    let fightTime: Duration
    let look: Duration
    let opening: Duration
    let quitting: Duration
    let closing: Duration
    let resting: Duration
    let lastOutput: Duration

    init(_ settings: Settings) {
        hidden = settings.time(.parkingTimeHidden)
        quiet = settings.time(.parkingDisplaysSettle)
        appearing = settings.time(.parkingDisplayAppears)
        leaving = settings.time(.parkingDisplayDisappears)
        goingBack = settings.time(.parkingDisplaysGoBack)
        arriving = settings.time(.parkingWindowArrives)
        returning = settings.time(.parkingWindowsReturn)
        movingLate = settings.time(.parkingWindowsMoveLate)
        selfMoves = settings.count(.parkingSelfMoves)
        ownWindows = settings.time(.parkingOwnWindowsAppear)
        pause = settings.time(.parkingPauseBetweenLooks)
        returnPause = settings.time(.parkingPauseBetweenReturns)
        request = settings.time(.parkingRequest)
        lastLookPause = settings.time(.parkingPauseBeforeLastLook)
        steady = settings.time(.parkingSteadyAfterSleep)
        missing = settings.time(.parkingDisplayMissingAfterSleep)
        waking = settings.time(.parkingLongestWaitAfterSleep)
        fightMoves = settings.count(.parkingFightMoves)
        fightTime = settings.time(.parkingFightTime)
        look = settings.time(.parkingPauseBetweenTrialLooks)
        opening = settings.time(.parkingTestAppOpens)
        quitting = settings.time(.parkingTestAppQuits)
        closing = settings.time(.parkingTestAppCloses)
        resting = settings.time(.parkingTestAppRests)
        lastOutput = settings.time(.parkingTestAppLastOutput)
    }
}

/// Why a test ended early.
enum Stop: Error, Equatable {
    case notSaved
    /// During a step or a trial that sleep makes worthless.
    case slept
    case unsteadyAfterSleep(waited: Duration)
    case requested
    /// Because of the parking display, and `--put-back` was not given.
    case displaysMoved
    /// The same with `--put-back`, but the owner may have done it.
    case displaysMovedDuringInput
    case putBackFailed
    /// By somebody else.
    case displaysChanged
    case displaysUnsteady
    case displaysNotListed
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
    /// Its size while it was hidden, if that was not the original one.
    var changedSize: CGSize?
    /// Physical displays that showed a part of it while it was hidden.
    var seenOn: Set<String> = []
    /// At some moment macOS gave no place for it, because it was closed, minimized or hidden.
    var wasUnseen = false
    /// Where it must return to. Differs from the original place only if its display changed.
    var target: CGRect
    /// Whether its application answered a request to return. Until then, it can still carry out the one to hide.
    var wasAskedBack = false
    /// When it was last seen back, before its target changed or the Mac slept.
    var inPlaceAt: Duration?
    /// The owner moved it once it was back. It is then left there, but stays saved.
    var wasTaken = false
    var selfMoves = SelfMoves()
    /// Nothing asks it to return any more.
    var isLeftAlone: Bool { wasTaken || selfMoves.isGivenUp }
    /// A wrong size that it had on the way back.
    var sizeOnReturn: CGSize?
    /// Set for a window that moved while the parking display was added or removed, although it was not hidden.
    var wasDisplaced = false
    /// Where it was right after the parking display was added.
    var displacedTo: CGRect?
    var final: CGRect?
    var hasReturned = false
    /// It kept moving itself and can stay where it is, so its place is not saved any more.
    var canStay = false
    /// Only for a window that did not return, or that macOS moved because of the parking display.
    var end: WindowState?
}

/// One run of any command but `plan`. Whatever happens after the start, `run` ends by returning the
/// windows or closing the test application, removing the display and comparing, in that order.
@MainActor
public final class ParkingTest {
    private enum Trial {
        case own
        case apps([String]?)
        case testApp(TestAppKind)
    }

    let mac: any ParkingMac
    let limits: ParkingLimits
    /// For the results.
    private let changedSettings: [String]
    private let trial: Trial
    private let isPutBackChosen: Bool
    /// Turned off for good if adding the display was used, stopped or failed, or at any change by somebody else.
    private var mayPutBack: Bool

    private var watch = DisplayWatch(start: [])
    /// How the physical displays should be: as at the start, or as somebody else changed them.
    private var expected: Arrangement = [:]
    private var somebodyChangedDisplays = false
    /// These two are measured with the clock that stands still during sleep.
    private var lastChange: Duration?
    private var lastDifference = Duration.zero
    private(set) var last: [ConnectedDisplay] = []
    /// Where each display of the start was seen last, by key.
    private var lastPlaces: [String: CGRect] = [:]
    /// False if macOS could not list the displays at the last look.
    private var isCurrent = true
    /// Set while a change to the physical displays is taken as a result of our own display.
    private var step: DisplayStep?
    /// When `parktest` began to add or remove its display.
    private var stepStart = Duration.zero
    private var wasCreated = false
    /// How often the application of a window did not answer the request to return it.
    private var failures: [Int: Int] = [:]
    /// Then the owner may have moved a window that was not hidden, so it is saved but not returned.
    private var wasUsedWhileAdding = false
    /// Only until its numbers are verified. The ID can change during sleep.
    private var newParkingID: UInt32?
    private var isVerified = false
    private(set) var parking: ConnectedDisplay?
    /// The sleep that was dealt with.
    private var knownSleep: SleepMark
    private var saved: SavedWindows?
    private var sleepNotes: [String] = []
    private var isParkingLost = false
    private var isCleaningUp = false
    private var windows: [TestedWindow] = []
    var appTrial: AppTrial?
    private(set) var testWindow: ChosenWindow?

    /// Nil for a command that starts no test.
    public init?(_ command: ParkingCommand, on mac: any ParkingMac, settings: Settings) {
        var limits = ParkingLimits(settings)
        var chosenTime: Duration?
        switch command {
        case .plan, .restore, .settings, .log: return nil
        case .own(let putBack, let hold):
            (trial, mayPutBack) = (.own, putBack)
            chosenTime = hold.map(Duration.minutes)
        case .apps(let names, let putBack, let hold):
            (trial, mayPutBack) = (.apps(names), putBack)
            chosenTime = hold.map(Duration.minutes)
        case .fightsBack(let putBack): (trial, mayPutBack) = (.testApp(.fighter), putBack)
        case .reopens(let putBack): (trial, mayPutBack) = (.testApp(.reopener), putBack)
        }
        isPutBackChosen = mayPutBack
        if let chosenTime { limits.hidden = chosenTime }
        self.mac = mac
        self.limits = limits
        changedSettings = settings.changes(for: .parktest, except: chosenTime == nil ? [] : [.parkingTimeHidden])
        knownSleep = mac.sleepMark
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
            let choice = AppChoice(appNames, on: mac, displays: displays, pause: limits.lastLookPause)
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
            guard savePositions(displays) else { throw .notSaved }
            do throws(Stop) { try addDisplay(at: place) } catch {
                noteDisplacedByAdding()
                throw error
            }
            noteDisplacedByAdding()
            switch (trial, testWindow) {
            case (.testApp(.fighter), let window?): try fight(window, at: place)
            case (.testApp, let window?): try reopen(window, at: place)
            default:
                try hideWindows(at: place)
                try hold(at: place)
            }
            // For a trial that sleep ended.
            if hasSlept { try checkOnce(at: place) }
        } catch {
            stop = error
            // The display was not added completely. Somebody else may be moving the others, so the removal must
            // not undo it either.
            if step != nil { mayPutBack = false }
        }

        isCleaningUp = true
        waitAfterSleep()
        returnWindows(movedWindows)
        closeTestApp()
        let before = lookAtWindows()
        let isGone = removeDisplay()
        waitAfterSleep()
        returnAfterRemoval(before)
        lookAgain()
        checkReturns(on: last.physical)
        mac.closeOwnWindows()
        let savedNote = deletePositions()
        let end = last.physical

        return ParkingReport(
            ParkingResults(
                stop: stop, windows: windows, areOwnWindows: isOwn, appTrial: appTrial, start: displays, end: end,
                notCompared: (isCurrent ? end.filter { !$0.hasMode } : displays).map(\.name),
                shifts: watch.shifts, isPutBackChosen: isPutBackChosen, isGone: isGone, parking: parking,
                gatherWindows: mac.gatherWindows ?? "gather-windows",
                sleepNotes: sleepNotes, savedNote: savedNote, changedSettings: changedSettings, ended: mac.now))
    }

    private var isOwn: Bool { if case .own = trial { true } else { false } }

    // MARK: Before the test

    private func reasonsNotToStart() -> [String] {
        if let problem = mac.lockProblem() { return [problem] }
        var reasons: [String] = []
        let file = SavedFile(on: mac)
        switch file {
        case .none: break
        case .unreadable, .otherVersion: reasons += file.reasonToStay(at: mac.savedPath) ?? []
        case .damaged: reasons.append(.savedDamaged + " Run parktest restore first.")
        case .windows(let saved):
            switch saved.isFromBeforeRestart(mac.macStart) {
            case nil: reasons.append(.macStartUnknown)
            case true: reasons.append(.savedBeforeRestart + " Run parktest restore first.")
            case false where saved.needsRestoring:
                reasons.append("An earlier test ended before every window was back. Run parktest restore first.")
            case false:
                if mac.mayBeOpen(saved) {
                    reasons.append(.testWindowOpen)
                } else if let problem = mac.deletionProblem() {
                    reasons.append(problem)
                }
            }
        }
        reasons += mac.applications.windowManagers.map(String.isRunning)
        if mac.gatherWindows == nil {
            reasons.append("gather-windows was not found beside parktest. It is needed if a window does not return.")
        }
        let missing = mac.missingDisplayParts
        if !missing.isEmpty {
            reasons.append("This version of macOS cannot create the display. Missing: \(missing.joined(separator: ", ")).")
        }
        if case .testApp(let kind) = trial {
            if !mac.hasTestApp(kind) {
                reasons.append("\(kind.name) was not found. Build it with make apps, and run parktest from the .build folder.")
            }
            if mac.applications.contains(where: { $0.bundleID == kind.bundleID }) {
                reasons.append("\(kind.name) is already running. Close it first.")
            }
        }
        if !isOwn { reasons += mac.accessProblems }
        return reasons
    }

    // MARK: Saved positions

    private var savedCommand: SavedWindows.Command {
        switch trial {
        case .own: .own
        case .apps: .apps
        case .testApp(let kind): kind == .reopener ? .reopens : .fightsBack
        }
    }

    private func savePositions(_ displays: [ConnectedDisplay]) -> Bool {
        guard let macStart = mac.macStart else { return false }
        var saved = SavedWindows(
            command: savedCommand, time: mac.date, macStart: macStart, displays: displays, windows: [])
        for window in windows.map(\.window) + [testWindow].compactMap(\.self) {
            guard let start = try? mac.processStart(of: window.pid) else { return false }
            saved.windows.append(
                SavedWindows.Window(
                    application: window.application, pid: window.pid, processStart: start, number: window.number,
                    frame: window.frame))
        }
        // Reading it back also proves that it can be understood after a crash.
        guard let data = try? saved.encoded(), SavedWindows(data) != nil, mac.save(data) == .done else { return false }
        self.saved = saved
        return mac.isSaved(data)
    }

    /// Keeps only the windows that are not back and may still be open. Says what is left or went wrong.
    private func deletePositions() -> String? {
        // Otherwise a window can be back where it belonged before, and its original place would be deleted.
        if savedCommand == .apps, wasCreated, haveDisplaysChanged() {
            for index in windows.indices { windows[index].canStay = false }
            return "The displays changed or the Mac slept at the end, so the place of every window is still saved. Run "
                + "parktest restore to try again."
        }
        // Its window may still be hidden.
        if saved != nil, let testApp = mac.testApp, testApp.end == nil { return .testWindowOpen }
        let lost = Set(windows.filter { $0.end?.isGone == false }.map(\.window.number))
        guard savedCommand == .apps, !lost.isEmpty, var saved else {
            return mac.deletionProblem()
        }
        saved.windows.removeAll { !lost.contains($0.number) }
        switch (try? saved.encoded()).map(mac.save) ?? .failed {
        case .done: return "The place of each window that is not back is still saved. Run parktest restore to try again."
        case .failed: return "The saved positions could not be updated, so parktest restore would return every window again."
        case .replaced: return .savedReplaced(mac.savedPath)
        }
    }

    private func openWindows(on displays: [ConnectedDisplay]) throws(Stop) -> [ChosenWindow] {
        let homes = displays.filter { !$0.state.isMirror }
        let numbers = mac.openOwnWindows(
            at: homes.map(startingPlace))
        // Lets the windows appear completely first.
        mac.wait(limits.ownWindows)
        var opened: [ChosenWindow] = []
        for (index, home) in homes.enumerated() {
            guard index < numbers.count, let frame = mac.frame(of: numbers[index]), home.frame.contains(frame)
            else { throw .windowNotOpened(display: home.name) }
            opened.append(
                ChosenWindow(number: numbers[index], pid: mac.pid, application: SavedWindows.ownApplication, frame: frame))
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
        let during = hasSlept ? .sleeping : step
        for reading in readings {
            let places = watch.start.map { (key: $0.key, frame: $0.frame) } + lastPlaces.map { (key: $0.key, frame: $0.value) }
            guard let displays = reading.displays?.recognizing(places).map({ $0.completed(from: last) }) else {
                lastDifference = mac.awake
                forgetSelfMoves()
                continue
            }
            for original in watch.start {
                if let now = displays.first(where: { $0.key == original.key }) { lastPlaces[original.key] = now.frame }
            }
            watch.note(displays, at: reading.time, during: during)
            if during == nil, displays.physical.arrangement != expected { isChanged = true }
            if displays.arrangement != last.arrangement { lastDifference = mac.awake }
            if displays.physical.arrangement != last.physical.arrangement { forgetSelfMoves() }
            last = displays
        }
        isCurrent = readings.last?.displays != nil
        if isChanged { acceptChange(last) }
        return last
    }

    /// macOS can have moved a window because of a change of the physical displays, and it was counted before the
    /// change was seen.
    private func forgetSelfMoves() {
        for index in windows.indices { windows[index].selfMoves = SelfMoves() }
    }

    /// Since the last look at them. Also if they are back as they were, if the Mac slept, and if macOS lists none.
    private func haveDisplaysChanged() -> Bool {
        lastDifference = .zero
        observe()
        return lastDifference != .zero || hasSlept
    }

    /// Looks until macOS lists the displays, because an earlier list says nothing about where they are now.
    /// False if it does not list them in time.
    @discardableResult
    private func lookAgain(while mayWait: () -> Bool = { true }) -> Bool {
        let end = mac.awake + limits.goingBack
        observe()
        while !isCurrent, mayWait() {
            guard mac.awake < end else { return false }
            mac.wait(limits.pause)
            observe()
        }
        return true
    }

    /// More of the same change can follow at any time, so no physical position is set from now on.
    private func acceptChange(_ displays: [ConnectedDisplay]) {
        expected = displays.physical.arrangement
        somebodyChangedDisplays = true
        lastChange = mac.awake
        mayPutBack = false
    }

    /// Whether the displays became quiet in time, in the state that `isDone` describes.
    private func settle(
        within limit: Duration, until isDone: ([ConnectedDisplay]) -> Bool = { _ in true }
    ) throws(Stop) -> Bool {
        let end = mac.awake + limit
        var earlier = observe()
        var quietSince = mac.awake
        while !isCurrent || !isDone(earlier) || mac.awake - quietSince < limits.quiet {
            if !isCleaningUp {
                if hasSlept { throw .slept }
                if mac.stopWasRequested { throw .requested }
            }
            guard mac.awake < end else { return false }
            mac.wait(limits.pause)
            let displays = observe()
            if !isCurrent || displays.arrangement != earlier.arrangement { quietSince = mac.awake }
            earlier = displays
        }
        return true
    }

    // MARK: Sleep

    /// Whether the Mac slept, or is about to, and the displays have not been judged since.
    private var hasSlept: Bool {
        mac.hasSlept(since: knownSleep)
    }

    /// Until the displays are steady, nothing is judged or moved, not even after Ctrl-C.
    /// False if they did not become steady in time.
    @discardableResult
    private func waitAfterSleep() -> Bool {
        guard hasSlept else { return true }
        mac.say("The Mac slept, or is about to. Nothing is moved until the displays are steady.")
        var sleep = mac.sleepMark
        var woke = mac.awake
        var wasAsleep = mac.isAsleep
        lastDifference = woke
        var isSteady = false
        while true {
            observe()
            if mac.hasSlept(since: sleep) {
                sleep = mac.sleepMark
                woke = mac.awake
            }
            // The Mac can run for minutes with its screens off before it really wakes.
            let isDark = mac.isAsleep && (last.physical.isEmpty || mac.isScreenAsleep)
            if isDark || wasAsleep && !mac.isAsleep { woke = mac.awake }
            wasAsleep = mac.isAsleep
            let quiet = mac.awake - max(woke, lastDifference)
            // Some displays need longer than others.
            let isAsExpected = isParkingAsExpected && expected.allSatisfy { key, state in
                last.contains { $0.key == key && $0.frame == state.frame }
            }
            isSteady = isCurrent && !last.physical.isEmpty && quiet >= (isAsExpected ? limits.steady : limits.missing)
            if isSteady, !mac.isAsleep { break }
            // Without news that the Mac has woken, the limit ends the wait too.
            if mac.awake - woke >= limits.waking { break }
            mac.wait(limits.pause)
        }
        noteSleep(for: sleep.time - knownSleep.time, isSteady: isSteady)
        knownSleep = sleep
        if !isSteady || last.physical.arrangement != expected { acceptChange(last) }
        for index in windows.indices { windows[index].inPlaceAt = nil }
        forgetSelfMoves()
        return isSteady
    }

    /// Whether the parking display should be there. It is not expected after macOS removed it once.
    private var isParkingExpected: Bool { newParkingID != nil && step != .removing && !isParkingLost }

    private var isParkingAsExpected: Bool {
        guard isParkingExpected else { return true }
        guard let now = parkingDisplay(in: last) else { return false }
        return parking.map { $0.frame == now.frame } ?? true
    }

    private func noteSleep(for time: Duration, isSteady: Bool) {
        var notes = [
            time > .clockTolerance ? "The Mac slept for \(time.text)." : "macOS announced sleep, but the Mac did not sleep."
        ]
        if !isSteady { notes.append("The displays did not become steady within \(limits.waking.plainText).") }
        if isParkingExpected, parkingDisplay(in: last) == nil {
            isParkingLost = true
            notes.append("macOS removed the parking display during sleep. parktest does not create it again.")
        }
        var hidden = movedWindows.map { (windows[$0].label(isOwn: isOwn), windows[$0].window.number) }
        if let testWindow, testWindow.pid == mac.testApp?.pid, mac.testApp?.end == nil {
            hidden.append((testWindow.application, testWindow.number))
        }
        if !hidden.isEmpty { notes.append("After that, the windows were here:") }
        for (label, number) in hidden {
            let place = mac.frame(of: number).map { "\($0.text), \(last.nameShowingMost(of: $0))" }
            notes.append("  \(label): \(place ?? "closed, minimized or hidden")")
        }
        sleepNotes += notes
        mac.say(notes.joined(separator: "\n"))
    }

    private func addDisplay(at place: ParkingPlace) throws(Stop) {
        observe()
        if hasSlept { throw .slept }
        if somebodyChangedDisplays { throw .displaysChanged }
        if mac.stopWasRequested { throw .requested }

        mac.say("Adding the parking display. The screens may blink.")
        (step, stepStart) = (.adding, mac.awake)
        wasCreated = true
        guard let id = mac.createParkingDisplay() else { throw .notCreated }
        newParkingID = id
        guard try settle(within: limits.appearing, until: { $0.contains { $0.id == id } }) else {
            throw observe().contains { $0.id == id } ? .displaysUnsteady : .neverAppeared
        }
        guard let created = parkingDisplay(in: observe()), created.hasParkingNumbers,
            created.serial == ParkingDisplay.serial
        else { throw .wrongNumbers }
        isVerified = true

        // A display that moved is returned in the same change that places ours.
        var origins = try originsToPutBack()
        step = .placing
        origins[try parkingID()] = place.frame.origin
        try apply(origins, orElse: .notPlaced)

        origins = try originsToPutBack()
        if !origins.isEmpty {
            origins[try parkingID()] = place.frame.origin
            try apply(origins, orElse: .putBackFailed)
        }
        let displays = observe()
        if hasSlept { throw .slept }
        guard displays.physical.arrangement == expected else { throw .putBackFailed }
        guard let parking = parkingDisplay(in: displays) else { throw .parkingDisplayChanged }
        self.parking = parking
        guard parking.frame == place.frame else { throw .misplaced(parking.frame) }
        guard !parking.state.isMirror else { throw .mirrored }
        if wasUsed { mayPutBack = false }
        step = nil
    }

    private func apply(
        _ origins: [UInt32: CGPoint], orElse refusal: Stop, until isDone: ([ConnectedDisplay]) -> Bool = { _ in true }
    ) throws(Stop) {
        let asked = watch.open(among: last.filter { origins[$0.id] != nil }.map(\.key))
        guard mac.setOrigins(origins) else { throw refusal }
        defer { watch.notePutBack(asked) }
        guard try settle(within: limits.appearing, until: isDone) else { throw .displaysUnsteady }
    }

    private func parkingDisplay(in displays: [ConnectedDisplay]) -> ConnectedDisplay? {
        guard isVerified else { return displays.first { $0.id == newParkingID } }
        // With two, nobody knows which one is ours.
        let found = displays.filter(\.hasParkingNumbers)
        return found.count == 1 && found[0].serial == ParkingDisplay.serial ? found[0] : nil
    }

    /// From the last look, because macOS can give the ID that it had before to a physical display.
    private func parkingID() throws(Stop) -> UInt32 {
        guard let parking = parkingDisplay(in: last) else { throw .parkingDisplayChanged }
        return parking.id
    }

    /// Empty if every physical display is in its place.
    private func originsToPutBack() throws(Stop) -> [UInt32: CGPoint] {
        guard lookAgain(while: { !hasSlept && !mac.stopWasRequested }) else { throw .displaysNotListed }
        if hasSlept { throw .slept }
        // An earlier list can have IDs that belong to other displays now.
        guard isCurrent else { throw .requested }
        let physical = last.physical
        guard physical.arrangement.isOnlyMoved(from: expected) else {
            // It is not certain any more which of the changes came from the owner.
            acceptChange(physical)
            throw .displaysChanged
        }
        if !mayPutBack, !watch.shifts.isEmpty { throw .displaysMoved }
        if physical.arrangement == expected { return [:] }
        if wasUsed { throw .displaysMovedDuringInput }
        return origins(for: physical)
    }

    /// macOS does not say who moved a display. The owner needs the mouse or the keyboard for it, so a move is
    /// not put back if one of them was used since `parktest` began to add or remove its display.
    private var wasUsed: Bool { wasUsed(since: stepStart) }

    private func wasUsed(since time: Duration) -> Bool { mac.lastInput.map { $0 >= time } ?? false }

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
        waitAfterSleep()
        (step, stepStart) = (.removing, mac.awake)
        mac.removeParkingDisplay()
        func isGone(_ displays: [ConnectedDisplay]) -> Bool {
            !displays.contains(where: \.hasParkingNumbers) && parkingDisplay(in: displays) == nil
        }
        _ = try? settle(within: limits.leaving) { isGone($0) && $0.physical.allSatisfy(\.hasMode) }
        waitAfterSleep()
        let physical = observe().physical
        if physical.arrangement != expected {
            if isCurrent, mayPutBack, !wasUsed, physical.arrangement.isOnlyMoved(from: expected) {
                try? apply(origins(for: physical), orElse: .putBackFailed) { $0.physical.arrangement == expected }
            } else {
                _ = try? settle(within: limits.goingBack) { $0.physical.arrangement == expected }
            }
        }
        return isGone(observe())
    }

    // MARK: Windows

    func checkOnce(at place: ParkingPlace) throws(Stop) {
        guard lookAgain(while: { !hasSlept && !mac.stopWasRequested }) else { throw .displaysNotListed }
        if hasSlept {
            let isSteady = waitAfterSleep()
            if isSteady { measureWindows(last) }
            if case .testApp = trial { throw .slept }
            if !isSteady { throw .unsteadyAfterSleep(waited: limits.waking) }
        }
        if mac.stopWasRequested { throw .requested }
        if somebodyChangedDisplays { throw .displaysChanged }
        guard let parking = parkingDisplay(in: last), parking.frame == place.frame
        else { throw .parkingDisplayChanged }
        self.parking = parking
        measureWindows(last)
    }

    private func measureWindows(_ displays: [ConnectedDisplay]) {
        for index in windows.indices where windows[index].hiddenSince != nil { measure(index, displays.physical) }
    }

    private func measure(_ index: Int, _ physical: [ConnectedDisplay]) {
        guard let frame = mac.frame(of: windows[index].window.number), let place = windows[index].parkedAt else {
            windows[index].wasUnseen = true
            return
        }
        windows[index].hiddenUntil = mac.now
        let size = windows[index].window.frame.size
        if !CGRect(origin: .zero, size: frame.size).isWithinOnePoint(of: CGRect(origin: .zero, size: size)) {
            windows[index].changedSize = frame.size
        }
        windows[index].drift = max(
            windows[index].drift, frame.distance(from: CGRect(origin: place, size: frame.size)))
        for display in physical where display.frame.covers(frame) { windows[index].seenOn.insert(display.name) }
    }

    /// Where the top left corner of a hidden window goes.
    func parkingCorner(at place: ParkingPlace) -> CGPoint {
        // Without an answer from macOS, this leaves room for a menu bar.
        let usable = (parking?.id).flatMap(mac.usableArea)
            ?? place.frame.divided(atDistance: 50, from: .minYEdge).remainder
        return place.frame.contains(usable.origin) ? usable.origin : place.frame.origin
    }

    private func hideWindows(at place: ParkingPlace) throws(Stop) {
        mac.say(
            "Hiding \(windows.count == 1 ? "1 window" : "\(windows.count) windows") for \(limits.hidden.plainText). "
                + "Press Ctrl-C to stop.")
        let corner = parkingCorner(at: place)
        for index in windows.indices {
            // Measuring the windows that are hidden already takes time, and the parking display can go meanwhile.
            repeat { try checkOnce(at: place) } while !isStillReady(at: place)
            let offset = CGFloat(index % 20) * Placement.offset
            let target = CGPoint(x: corner.x + offset, y: corner.y + offset)
            let number = windows[index].window.number
            windows[index].parkedAt = target
            do { try mac.setPosition(target, of: number) } catch {
                throw .noAnswer(application: windows[index].window.application)
            }
            _ = mac.wait(for: number, limits: limits) { $0.distance(from: CGRect(origin: target, size: $0.size)) <= 1 }
            windows[index].hiddenSince = mac.now
        }
    }

    /// If not, `checkOnce` says why or waits.
    private func isStillReady(at place: ParkingPlace) -> Bool {
        observe()
        return isCurrent && !hasSlept && !somebodyChangedDisplays && parkingDisplay(in: last)?.frame == place.frame
    }

    private func hold(at place: ParkingPlace) throws(Stop) {
        // Minutes on the clock on the wall, so the time that the Mac sleeps counts too.
        let end = mac.now + limits.hidden
        while mac.now < end {
            try checkOnce(at: place)
            mac.wait(limits.pause)
        }
        try checkOnce(at: place)
    }

    /// Also returns a window whose application did not answer, because it may still carry out the
    /// request to hide it later. The displays can keep changing meanwhile, and the places with them.
    /// `mayReturn` is asked again before each window. One that the owner took is left alone.
    private func returnWindows(_ moved: [Int], while mayReturn: (Int) -> Bool = { _ in true }) {
        func mayMove(_ index: Int) -> Bool { !windows[index].isLeftAlone && mayReturn(index) }
        guard !moved.isEmpty else { return }
        var end = mac.awake + limits.returning
        var isDone = false
        while !isDone, moved.contains(where: mayMove) {
            if hasSlept {
                waitAfterSleep()
                end = mac.awake + limits.returning
            }
            chooseTargets(for: Array(windows.indices), on: observe().physical)
            giveBack(moved, until: end + limits.returning, while: mayMove)
            mac.wait(limits.returnPause)
            observe()
            guard isReturnComplete(moved.filter(mayMove)) || mac.awake >= end else { continue }

            // Some applications change their windows a moment later.
            mac.wait(limits.lastLookPause)
            chooseTargets(for: Array(windows.indices), on: observe().physical)
            giveBack(moved, until: end + limits.returning, while: mayMove)
            observe()
            isDone = isReturnComplete(moved.filter(mayMove)) || mac.awake >= end && !hasSlept
        }
    }

    /// Right after the display was added, or could not be. macOS moves only a window that is not wholly on one
    /// display. Any other one was moved by somebody else, or goes back with its display.
    private func noteDisplacedByAdding() {
        guard wasCreated else { return }
        wasUsedWhileAdding = wasUsed
        for index in windows.indices {
            windows[index].displacedTo = displacedPlace(of: index)
            windows[index].wasDisplaced = windows[index].displacedTo != nil
        }
    }

    /// Also after a click or a key press. The window is then not returned, but its place stays saved.
    private func noteDisplaced() {
        guard wasCreated else { return }
        for index in windows.indices where windows[index].parkedAt == nil && displacedPlace(of: index) != nil {
            windows[index].wasDisplaced = true
        }
    }

    /// Nil for a window in its original place, and for one that was wholly on one display.
    private func displacedPlace(of index: Int) -> CGRect? {
        mac.frame(of: windows[index].window.number).flatMap { isDisplaced(index, at: $0) ? $0 : nil }
    }

    private func isDisplaced(_ index: Int, at frame: CGRect) -> Bool {
        let original = windows[index].window.frame
        return !frame.isWithinOnePoint(of: original) && !watch.start.contains { $0.frame.contains(original) }
    }

    /// What was seen right before the parking display was removed, or after a later sleep.
    private struct Look {
        /// Before the first window was looked at.
        let time: Duration
        let sleep: SleepMark
        let arrangement: Arrangement
        /// The windows that were where they belong, or where macOS put them.
        let windows: [Int]
    }

    /// Reads each place only once, so that no move can fall between two readings.
    private func lookAtWindows() -> Look {
        let (time, sleep, arrangement) = (mac.awake, knownSleep, expected)
        let chosen = windows.indices.filter { index in
            lookWhetherTaken(index)
            guard windows[index].parkedAt == nil else { return isBack(index) }
            // One that was not hidden yet counts too, as long as nobody has moved it.
            guard let frame = mac.frame(of: windows[index].window.number) else { return false }
            // A slow application can have moved it since the display was added.
            if wasCreated, isDisplaced(index, at: frame) { windows[index].wasDisplaced = true }
            return [windows[index].window.frame, windows[index].displacedTo].contains { $0?.isWithinOnePoint(of: frame) == true }
        }
        return Look(time: time, sleep: sleep, arrangement: arrangement, windows: chosen)
    }

    /// macOS can have moved windows that were back already, and can still do so.
    private func returnAfterRemoval(_ before: Look) {
        guard wasCreated else { return }
        var look = before
        repeat {
            noteDisplaced()
            if knownSleep == look.sleep {
                returnAgain(look.windows, since: look)
            } else {
                // Everything can be different after sleep, so the time to watch starts again too.
                returnWindows(movedWindows)
                look = lookAtWindows()
            }
        } while !watchForLateMoves(since: look)
        noteDisplaced()
    }

    /// When the parking display comes or goes, macOS moves a window that is not wholly on one display onto one.
    /// A change of the displays, a click or a key press means that the owner may have moved it instead.
    @discardableResult
    private func returnAgain(_ chosen: [Int], since look: Look) -> Bool {
        guard isCurrent, !hasSlept, !wasUsed(since: look.time), expected == look.arrangement,
            last.physical.arrangement == look.arrangement
        else { return false }
        // A display can have gone before any window was hidden.
        chooseTargets(for: Array(windows.indices), on: last.physical)
        // One that was not hidden belongs in its original place and nowhere else.
        func belongsThere(_ index: Int) -> Bool {
            windows[index].parkedAt != nil || windows[index].target == windows[index].window.frame
        }
        var silent = SilentApplications(request: limits.request)
        let displaced = chosen.filter { index in
            guard isElsewhere(index), belongsThere(index), !windows[index].isLeftAlone,
                windows[index].parkedAt != nil || windows[index].displacedTo == nil || !wasUsedWhileAdding
            else { return false }
            // While macOS changes to another Space, a window seems to be somewhere else. Its application then
            // does not list it, or does not answer. It is looked at again later.
            return state(of: windows[index], skipping: &silent).isOpen
        }
        guard !displaced.isEmpty else { return false }
        let names = Set(displaced.map { windows[$0].window.application }).sorted().joined(separator: ", ")
        mac.say("macOS moved windows because of the parking display. Returning them again: \(names).")
        for index in displaced { windows[index].wasDisplaced = true }
        returnWindows(displaced) { index in
            // A display can leave at any moment, and then the target is wrong.
            let isThere = windows[index].parkedAt != nil
                || belongsThere(index) && observe().physical.arrangement == look.arrangement && isCurrent
            return isThere && !wasUsed(since: look.time)
        }
        return true
    }

    /// False without a place, because it was then closed, minimized or hidden.
    private func isElsewhere(_ index: Int) -> Bool {
        mac.frame(of: windows[index].window.number).map { !$0.isWithinOnePoint(of: windows[index].target) } ?? false
    }

    /// The window of a slow application can move seconds after the others, for example while a game is in front.
    /// After a click or a key press, nothing is returned any more. The watch still goes on, because the place of a
    /// window that moves then must stay saved. False if the Mac slept.
    private func watchForLateMoves(since look: Look) -> Bool {
        let physical = last.physical
        func isAtEdge(_ index: Int) -> Bool { !physical.contains { $0.frame.contains(windows[index].target) } }
        // Also one that was on its way, or seemed to be on another Space.
        let watched = look.windows.filter { isAtEdge($0) || isElsewhere($0) }
        // macOS can have given no place for one at an edge. It is not returned then, but its place stays saved.
        guard !watched.isEmpty || windows.indices.contains(where: isAtEdge) else { return knownSleep == look.sleep }
        mac.say("Watching for windows that macOS moves late. Do not touch anything yet.")
        var end = mac.awake + limits.movingLate
        // For a window that never stays.
        let latest = end + limits.returning
        defer { mac.note(.watchEnded) }
        while mac.awake < min(end, latest) {
            mac.wait(limits.returnPause)
            observe()
            // Before sleep, because the key that wakes the Mac counts as one too.
            mac.note(.lookBegan)
            for index in windows.indices { lookWhetherTaken(index) }
            mac.note(.lookEnded(windows: windows.count))
            if returnAgain(watched, since: look) { end = mac.awake + limits.movingLate }
            if hasSlept { waitAfterSleep() }
            if knownSleep != look.sleep { return false }
        }
        return true
    }

    /// Also counts how often a window left by itself after it was back.
    ///
    /// If a window was back, and then came a click or a key press, the owner may have moved it. One on the parking
    /// display was not moved by the owner: a slow application carried out the request to hide it late.
    private func lookWhetherTaken(_ index: Int) {
        guard windows[index].wasAskedBack, !windows[index].selfMoves.isGivenUp, isCurrent, !hasSlept,
            last.physical.arrangement == expected
        else { return }
        let time = mac.awake
        guard let frame = mac.frame(of: windows[index].window.number) else { return }
        let isBack = frame.isWithinOnePoint(of: windows[index].target)
        if isBack {
            windows[index].inPlaceAt = time
        } else if parking?.frame.contains(frame.origin) == true {
            windows[index].selfMoves.forget()
        } else if windows[index].parkedAt != nil, let inPlaceAt = windows[index].inPlaceAt, wasUsed(since: inPlaceAt) {
            windows[index].wasTaken = true
        }
        guard !windows[index].wasTaken else { return }
        // macOS can move windows whenever the displays change.
        if let backAt = windows[index].selfMoves.backAt, lastDifference > backAt { windows[index].selfMoves.forget() }
        if windows[index].selfMoves.see(frame, at: time, target: windows[index].target, most: limits.selfMoves) {
            mac.note(.gaveUp(windows[index].window.number, times: windows[index].selfMoves.count))
        }
    }

    private var movedWindows: [Int] { windows.indices.filter { windows[$0].parkedAt != nil } }

    private func isReturnComplete(_ moved: [Int]) -> Bool {
        let isQuiet = lastChange.map { mac.awake - $0 >= limits.quiet } ?? true
        return isCurrent && !hasSlept && isQuiet && moved.allSatisfy(isBack)
    }

    /// Reads it anew each time. An unknown place is no proof, unless the window is closed.
    private func isBack(_ index: Int) -> Bool {
        guard let frame = mac.frame(of: windows[index].window.number) else { return state(of: windows[index]).isGone }
        return windows[index].wasAskedBack && frame.isWithinOnePoint(of: windows[index].target)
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
            if let display = physical.first(where: { $0.key == home.key }) {
                let place = original.following(home.frame, to: display.frame)
                if display.state == home.state || visible.haveInView(place), isAllShown(place, of: index, on: physical) { target = place }
            }
            if target != windows[index].target {
                windows[index].inPlaceAt = nil
                windows[index].selfMoves.forget()
            }
            windows[index].target = target
            mac.note(.wanted(windows[index].window.number, target))
        }
    }

    /// Whether these displays show as much of the window as at the start.
    private func isAllShown(_ place: CGRect, of index: Int, on now: [ConnectedDisplay]) -> Bool {
        mac.isShown(
            place, on: now, asMuchAs: windows[index].window.frame, on: watch.start.map { ($0.key, $0.frame) })
    }

    /// One round. An application that does not answer is asked only once at first, and after all others in the
    /// next round, so that it does not hold them up. Then the windows that were never asked get their turn if
    /// their application answers, because only some of its windows may be stuck. That goes on until `end`.
    private func giveBack(_ moved: [Int], until end: Duration, while mayMove: (Int) -> Bool) {
        let slow = Set(failures.keys.map { windows[$0].window.pid })
        let turns = moved.enumerated().sorted { one, other in
            let ranks = [one, other].map { slow.contains(windows[$0.element].window.pid) ? 1 + failures[$0.element, default: 0] : 0 }
            return (ranks[0], one.offset) < (ranks[1], other.offset)
        }.map(\.element)
        // The owner is asked about last, because the other questions take time.
        func isWaiting(_ index: Int) -> Bool {
            lookWhetherTaken(index)
            return !hasSlept && !isBack(index) && !hasSlept && mayMove(index)
        }
        /// Whether the application answered.
        func ask(_ index: Int) -> Bool {
            windows[index].selfMoves.forget()
            do {
                try mac.put(windows[index].window.number, at: windows[index].target, limits: limits, mayCorrect: { mayMove(index) }) { size in
                    if !size.isWithinOnePoint(of: windows[index].window.frame.size) { windows[index].sizeOnReturn = size }
                }
                windows[index].wasAskedBack = true
                lookWhetherTaken(index)
                failures[index] = nil
                return true
            } catch {
                failures[index, default: 0] += 1
                return false
            }
        }
        var silent: [Int32] = []
        for index in turns where !silent.contains(windows[index].window.pid) && isWaiting(index) && !ask(index) {
            silent.append(windows[index].window.pid)
        }
        for pid in silent {
            for index in turns where windows[index].window.pid == pid && failures[index] == nil && !isBack(index) {
                guard mac.awake < end, !hasSlept, mac.answers(pid) else { break }
                if isWaiting(index) { _ = ask(index) }
            }
        }
    }

    /// Measures the windows on the displays as they are at the end. A window that is in the right
    /// place for an earlier arrangement, or that no display shows, has not returned. Without a list of the
    /// displays from now, none has.
    private func checkReturns(on physical: [ConnectedDisplay]) {
        chooseTargets(for: Array(windows.indices), on: physical)
        var silent = SilentApplications(request: limits.request)
        for index in windows.indices {
            let end = state(of: windows[index], skipping: &silent)
            // Read together with the state, because the owner can have moved the window since an earlier look.
            windows[index].final = end.frame ?? mac.frame(of: windows[index].window.number)
            judge(index, end, on: physical)
        }
        // Slow applications can make this take long, and then the first windows can have moved again.
        let listed = isOwn ? [] : mac.listedWindows() ?? []
        for index in windows.indices where wasCreated && (windows[index].hasReturned || windows[index].canStay) && !isOwn {
            let window = windows[index].window
            windows[index].final = listed.first { $0.number == window.number && $0.pid == window.pid }?.frame
            judge(index, windows[index].final.map(WindowState.open) ?? .noPlace, on: physical)
        }
        for window in windows where window.parkedAt != nil {
            mac.note(.ended(window.window.number, window.hasReturned ? .back : window.canStay ? .left : window.end?.asEnd ?? .notBack))
        }
    }

    private func judge(_ index: Int, _ end: WindowState, on physical: [ConnectedDisplay]) {
        windows[index].hasReturned = isCurrent && end.isOpen && isInPlace(windows[index], on: physical)
        windows[index].canStay = !windows[index].hasReturned && windows[index].selfMoves.isGivenUp && isCurrent && end.isOpen
            && windows[index].final.map { mac.canStay($0, on: physical) } == true
        if wasCreated, !windows[index].hasReturned, !windows[index].canStay { keepIfNeeded(index, end, on: physical) }
    }

    /// Sets the end of a window that has not returned, unless its place is no longer needed.
    private func keepIfNeeded(_ index: Int, _ end: WindowState, on physical: [ConnectedDisplay]) {
        // It can have moved since the last look.
        if windows[index].parkedAt == nil, let final = windows[index].final, isDisplaced(index, at: final) {
            windows[index].wasDisplaced = true
        }
        if windows[index].parkedAt != nil || isStillDisplaced(index) || !isOwn && !end.isGone && mayBeMisplaced(windows[index], on: physical) {
            windows[index].end = end
        }
    }

    /// One on another Space can be in its place although its application does not list it.
    private func isStillDisplaced(_ index: Int) -> Bool {
        windows[index].wasDisplaced && windows[index].final?.isWithinOnePoint(of: windows[index].window.frame) != true
    }

    /// The original place counts even if the display moved after the return, as long as that display still shows
    /// the whole window. A request to hide that was not followed by an answered one to return can still be carried out.
    private func isInPlace(_ window: TestedWindow, on physical: [ConnectedDisplay]) -> Bool {
        guard let final = window.final, window.parkedAt == nil || window.wasAskedBack else { return false }
        let home = physical.filter { $0.key == window.home.key }
        return final.isWithinOnePoint(of: window.target) && mac.usableDisplays(physical).haveInView(final)
            || final.isWithinOnePoint(of: window.window.frame) && mac.usableDisplays(home).showAll(of: final)
    }

    /// Whether the place of a window that was never hidden is still needed. If a display changed because of
    /// `parktest`, it is, unless the window is wholly in view and its own display is gone or did not show it.
    private func mayBeMisplaced(_ window: TestedWindow, on physical: [ConnectedDisplay]) -> Bool {
        let visible = mac.usableDisplays(physical)
        guard isCurrent, let final = window.final, visible.haveInView(final) else { return true }
        let shifts = watch.shifts.filter { $0.step != nil || $0.laterStep != nil }
        if !shifts.isEmpty, !visible.showAll(of: final) { return true }
        return physical.contains { $0.key == window.home.key }
            && shifts.contains { $0.original.frame.covers(window.window.frame) }
    }

    private func state(of window: TestedWindow) -> WindowState {
        var silent = SilentApplications(request: limits.request)
        return state(of: window, skipping: &silent)
    }

    private func state(of window: TestedWindow, skipping silent: inout SilentApplications) -> WindowState {
        if !isOwn, let saved = saved?.windows.first(where: { $0.number == window.window.number }) {
            return mac.state(of: saved, skipping: &silent)
        }
        // Only parktest itself closes its windows, and it does that last.
        return mac.frame(of: window.window.number).map(WindowState.open) ?? .noPlace
    }
}
