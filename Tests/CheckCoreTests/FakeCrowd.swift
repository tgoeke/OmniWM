import CoreGraphics
import OmniparkSettings
import TestAppCore

@testable import CheckCore

/// Ways in which the tools or macOS go wrong.
enum CrowdFault: CaseIterable, Sendable {
    // gather-windows
    case losesAWindow, saysZeroWithWindowsLeft, namesTooFew, neverFinishesTheRescue, resizes
    case movesTheOwnersWindow, rescuePrintsATitle, rescueNeverEnds, saysOneWithEveryWindowBack
    // parktest
    case leavesATestWindowOut, hidesOneLess, leavesAPieceInView, showsAWindowForAMoment, hidesTooShortly
    case doesNotReturnATestWindow, returnsTwoPointsOff, returnsAnotherSize, doesNotReturnTheOwnersWindow
    case parktestPrintsATitle, parktestCrashes, parktestNeverEnds, parktestIsSlow
    // The end
    case leavesTheParkingDisplay, leavesADisplayMoved, movesTheTerminal, leavesATestApplication
}

/// Many invented windows, with stand-ins for `gather-windows` and `parktest` that work or have one fault.
@MainActor final class FakeCrowd: CrowdedDesk {
    static let parking = CGRect(x: 4500, y: 2400, width: 1920, height: 3900)

    let settings: Settings
    var fault: CrowdFault?
    var omniWMIsRunning = false
    var isTrusted = true
    var parktestHasSavedPositions = false
    var alreadyRuns = false
    var screens = [FakeDesk.main, FakeDesk.right]
    var pointer = CGPoint.zero
    var list: [Window]? = [
        Window(
            number: 1, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
            frame: CGRect(x: 100, y: 100, width: 800, height: 600)),
        Window(
            number: 2, pid: 2, application: "Terminal", isTest: false, isOnScreen: true,
            frame: CGRect(x: 900, y: 100, width: 800, height: 600)),
        Window(
            number: 3, pid: 3, application: "Mail", isTest: false, isOnScreen: false,
            frame: CGRect(x: 900, y: 100, width: 800, height: 600)),
    ]
    /// How many windows one run of `gather-windows` can move in its time.
    var movesPerRun = 1000
    /// How many windows do not open.
    var missing = 0
    var memory: [Int?] = [800, 900, 1000].map { $0 * 1_048_576 }
    var refusal: String?
    /// Test applications that do not answer the first run, so that none of their windows moves.
    var silentAtFirst: Set<Int32> = []
    /// Added to the output of every run of `gather-windows`, which then gives 1.
    var warning: String?
    /// What to do right before a step, such as pressing Ctrl-C. "wait" comes with each wait.
    var before: (FakeCrowd, _ step: String) -> Void = { _, _ in }
    var macOSPullsBack = false
    var doesNotMove = false

    private(set) var now = Duration.zero
    private(set) var wasStopped = false
    private(set) var parkingDisplay: CGRect?
    private(set) var steps: [String] = []
    private(set) var said: [String] = []
    private(set) var counts: [Int] = []
    /// The places where the test windows were when `parktest` started.
    private(set) var places: [CGRect] = []
    private(set) var parktestLimit: Duration?
    private(set) var opened = 0
    private var title = ""

    init(_ settings: Settings = Settings()) { self.settings = settings }

    var displayFrames: [CGRect] { physicalDisplays + [parkingDisplay].compactMap(\.self) }
    var physicalDisplays: [CGRect] { screens.map(\.frame) }
    var testApplicationIsRunning: Bool { alreadyRuns || tests.count > 0 || fault == .leavesATestApplication && opened > 0 }
    var tests: [Window] { (list ?? []).filter(\.isTest) }

    func windows() -> [Window]? { list }
    func isOpen(_ window: Window) -> Bool { false }
    func reportedWindows(of pid: Int32) -> Set<Int>? { [] }
    func open(_ kind: TestWindow, at frame: CGRect, title: String) -> Int? { nil }
    func isStillFrozen(_ window: Int) -> Bool { false }
    func close(_ windows: [Int]) {}
    func say(_ text: String) { said.append(text) }

    func closeAll() {
        steps.append("close")
        list?.removeAll(where: \.isTest)
    }

    /// Closes the test windows, as the real one does.
    func pressCtrlC() {
        wasStopped = true
        list?.removeAll(where: \.isTest)
    }

    func wait(_ duration: Duration) {
        now += duration
        before(self, "wait")
    }

    func windowSystemMemory() -> Int? { memory.isEmpty ? nil : memory.removeFirst() }

    private func start(_ step: String) {
        steps.append(step)
        before(self, step)
    }

    func openMany(_ counts: [Int], at frames: [CGRect], title: String) -> [[Int]] {
        start("open")
        guard !wasStopped else { return [] }
        (self.counts, self.title) = (counts, title)
        var numbers: [[Int]] = []
        for (index, count) in counts.enumerated() {
            numbers.append((0..<count).map { 100 + opened + $0 })
            opened += count
            for number in numbers[index].dropLast(index == 2 ? missing : 0) {
                list?.append(
                    Window(
                        number: number, pid: Int32(100 + index), application: TestAppKind.windows.name, isTest: true,
                        isOnScreen: true, frame: frames[index]))
            }
        }
        return numbers
    }

    func move(_ places: [Int: CGPoint]) -> Bool {
        start("move")
        guard !doesNotMove else { return false }
        for (number, place) in places {
            change(number) { $0.frame.origin = macOSPullsBack && place.x > 4400 ? CGPoint(x: 4000, y: place.y) : place }
        }
        return true
    }

    func change(_ number: Int, _ body: (inout Window) -> Void) {
        guard let index = list?.firstIndex(where: { $0.number == number }) else { return }
        body(&list![index])
    }

    // MARK: The stand-ins

    func gatherWindows(_ arguments: [String], limit: Duration) -> Run {
        start("gather \(arguments.joined())")
        let name = TestAppKind.windows.name
        let allLost = tests.filter { $0.frame.minX > 4400 }
        let lost = allLost.filter { !silentAtFirst.contains($0.pid) }.map(\.number)
        let silent = allLost.count - lost.count
        if arguments == ["--dry-run"] {
            guard let refusal else { return Run(output: "No window is out of reach.\nSkipped: 0 minimized", status: 0, seconds: 0.5) }
            return Run(output: refusal, status: 1, seconds: 0.5)
        }
        if fault == .rescueNeverEnds { return Run(output: "", status: 137, seconds: 10, ended: false) }
        let most = fault == .neverFinishesTheRescue ? 1 : fault == .saysZeroWithWindowsLeft || fault == .namesTooFew ? 120 : movesPerRun
        var moved = lost.prefix(most)
        if fault == .losesAWindow { moved = moved.dropLast() }
        for (index, number) in moved.enumerated() {
            change(number) {
                $0.frame.origin = CGPoint(x: index % 50 * 30, y: 30 + index % 50 * 30)
                if fault == .resizes, index == 0 { $0.frame.size.height -= 2 }
            }
        }
        if fault == .movesTheOwnersWindow { change(1) { $0.frame.origin.x += 3 } }
        let left = lost.count - moved.count
        var lines = ["Moved \(moved.count) windows to the main display:", "  \(name): \(moved.count)"]
        if silent > 0 {
            lines.append("\(name) did not answer, so its windows could not be checked.")
            silentAtFirst = []
        }
        if left > 0, fault != .losesAWindow {
            let named = fault == .namesTooFew ? left - 1 : left
            lines += ["Could not finish with \(named) windows in time. They may have moved, or may still move:", "  \(name): \(named)"]
        }
        if let warning { lines.append(warning) }
        if fault == .rescuePrintsATitle { lines.append(title) }
        let isOne = fault == .saysOneWithEveryWindowBack || silent > 0 || warning != nil || left > 0 && ![.saysZeroWithWindowsLeft, .losesAWindow].contains(fault)
        return Run(output: lines.joined(separator: "\n"), status: isOne ? 1 : 0, seconds: left > 0 ? 8 : 3.21)
    }

    func parktest(_ arguments: [String], limit: Duration, look: () -> Void) -> ParktestRun {
        start("parktest \(arguments.joined(separator: " "))")
        parktestLimit = limit
        places = tests.map(\.frame)
        let began = now
        guard !wasStopped else { return ParktestRun(run: Run(output: "", status: 127, seconds: 0)) }
        if let refusal { return ParktestRun(run: Run(output: refusal, status: 2, seconds: 1)) }
        /// Ctrl-C closes the test windows only after `parktest` has returned them.
        func pause(_ duration: Duration) {
            look()
            now += duration
            before(self, "parktest")
        }
        func run(_ lines: [String], _ status: Int32, ended: Bool = true) -> Run {
            Run(output: lines.joined(separator: "\n"), status: status, seconds: (now - began).inSeconds, ended: ended)
        }

        // macOS moves a display meanwhile, and parktest puts it back.
        let main = screens
        screens[1] = Screen(frame: main[1].frame.offsetBy(dx: 1920, dy: 0), usable: main[1].usable, isMain: false)
        parkingDisplay = Self.parking
        pause(.seconds(1))
        screens = main
        let old = (list ?? []).filter { $0.isOnScreen && $0.application != "Terminal" }
        var lines = ["Adding the parking display. The screens may blink.", "Hiding \(old.count) windows for 20 seconds. Press Ctrl-C to stop."]
        var chosen = old
        if fault == .leavesATestWindowOut { chosen = chosen.filter { $0.number != 100 }; lines[1] = "Hiding \(chosen.count) windows for" }
        if fault == .hidesOneLess { chosen = chosen.filter { $0.number != 1 } }
        for (index, window) in chosen.enumerated() {
            let offset = CGFloat(index % 20 * 30)
            change(window.number) { $0.frame.origin = CGPoint(x: Self.parking.minX + offset, y: Self.parking.minY + 30 + offset) }
            if fault == .leavesAPieceInView, window.number == 100 { change(100) { $0.frame.origin = CGPoint(x: 4499, y: 2399) } }
            pause(.milliseconds(100))
            if isStopping { break }
        }
        if fault == .parktestCrashes {
            parkingDisplay = nil
            return ParktestRun(run: run(lines, 137))
        }
        let end = now + (fault == .hidesTooShortly ? .seconds(10) : settings.time(.parkingTimeHidden))
        while now < end, !isStopping {
            let isShown = fault == .showsAWindowForAMoment && end - now < .seconds(10) && end - now > .seconds(9)
            if fault == .showsAWindowForAMoment { change(100) { $0.frame.origin.x = isShown ? 100 : Self.parking.minX } }
            pause(.milliseconds(100))
        }
        for window in chosen {
            if fault == .doesNotReturnATestWindow, window.number == 100 { continue }
            if fault == .doesNotReturnTheOwnersWindow, window.number == 1 { continue }
            change(window.number) { $0.frame = window.frame }
            if fault == .returnsTwoPointsOff, window.number == 100 { change(100) { $0.frame.origin.y += 2 } }
            if fault == .returnsAnotherSize, window.number == 100 { change(100) { $0.frame.size.width += 2 } }
            pause(.milliseconds(50))
        }
        if fault == .movesTheTerminal { change(2) { $0.frame.origin.x += 40 } }
        if fault == .leavesADisplayMoved {
            screens[1] = Screen(frame: main[1].frame.offsetBy(dx: 1920, dy: 0), usable: main[1].usable, isMain: false)
        }
        pause(.seconds(1))
        if fault == .parktestNeverEnds {
            return ParktestRun(run: run(lines, -1, ended: false), wasAskedToStop: true, isStillRunning: true)
        }
        if fault != .leavesTheParkingDisplay { parkingDisplay = nil }
        if fault == .parktestPrintsATitle { lines.append("  \(title): it is at (1, 2)") }
        lines += [
            "1. Did the windows stay where they were put?", "  Notes from Main: yes, within 1 point of its place",
            "3. Did the physical displays stay where they were?", "  Main: yes",
            "  Right: no, moved by 1920 across and 0 down, then it was put back",
        ]
        if isStopping { pressCtrlC() }
        return ParktestRun(run: run(lines, isStopping ? 2 : 1), wasAskedToStop: fault == .parktestIsSlow)
    }

    /// Ctrl-C while `parktest` runs.
    var isStopping = false
}
