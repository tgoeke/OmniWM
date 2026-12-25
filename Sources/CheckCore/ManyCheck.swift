import CoreGraphics
import OmniparkSettings
import TestAppCore

/// The numbers are those of the acceptance criteria in story S1.09. The crash test, 4, is done by hand, and 7 is
/// about the order of the runs.
enum ManyCriterion: Int, Judged {
    case open = 1, rescue, hide
    case leave = 5, memory
    case titles = 8

    var name: String {
        switch self {
        case .open: "Many test windows are open, on every display"
        case .rescue: "gather-windows brings them all back"
        case .hide: "parktest hides and returns every window"
        case .leave: "The Mac is as it was"
        case .memory: "Memory of the macOS window system"
        case .titles: "No title is printed"
        }
    }
}

/// Opens many test windows, and runs `gather-windows` and `parktest` with them from the outside.
@MainActor public final class ManyCheck {
    private static let applicationCount = 4
    private static let mostRuns = 5
    private static let windowSize = CGSize(width: 300, height: 200)

    private let desk: any CrowdedDesk
    private let options: ManyOptions
    private let title: String
    private let settings: Settings
    private var results = Results<ManyCriterion>()
    private var hasOpened = false
    private var displays: [CGRect] = []
    private var start: [Window] = []
    private var tests: Set<Int> = []
    /// Where the test windows are on the displays.
    private var places: [Int: CGPoint] = [:]
    private var memory: [(when: String, bytes: Int?)] = []
    private var toolRuns = 0
    /// The latest run of `gather-windows`, unless it printed a title.
    private var shownRun: Run?

    /// `marker` must be a text that appears nowhere else.
    public static func run(
        on desk: any CrowdedDesk, options: ManyOptions, marker: String, settings: Settings
    ) -> CheckReport {
        let check = ManyCheck(on: desk, options: options, title: marker, settings: settings)
        var reason: String?
        do throws(CannotCheck) {
            try check.checkEverything()
            if options.keepOpen { check.keepOpen() }
        } catch {
            // After Ctrl-C, any step can fail in any way.
            reason = desk.wasStopped ? "The check was stopped early." : error.reason
        }
        desk.closeAll()
        var report: CheckReport
        if check.hasOpened {
            check.judgeTheEnd()
            report = check.results.report(stoppedBecause: reason, last: .leave)
        } else {
            report = CheckReport(
                lines: [reason ?? "Nothing was checked.", "No test window was opened and nothing was moved."], status: 2)
        }
        report.lines += settings.changes(for: .many)
        return report
    }

    private init(on desk: any CrowdedDesk, options: ManyOptions, title: String, settings: Settings) {
        self.desk = desk
        self.options = options
        self.title = title
        self.settings = settings
    }

    private func checkEverything() throws(CannotCheck) {
        try confirmReady()
        memory.append(("before", desk.windowSystemMemory()))
        try confirmNotStopped()
        try openWindows()
        try rescue()
        try hide()
        let text = memory.map { "\($0.when) \($0.bytes.map(megabytes) ?? "not measured")" }.joined(separator: ", ")
        if memory.allSatisfy({ $0.bytes != nil }) {
            results.measured(.memory, text)
        } else {
            results.couldNotRun(.memory, text)
        }
    }

    // MARK: Before anything opens

    private func confirmReady() throws(CannotCheck) {
        try confirmTimeIsEnough()
        _ = try desk.confirmReady()
        guard !desk.parktestHasSavedPositions else {
            throw CannotCheck(reason: "An earlier parktest left saved positions. Run parktest restore first.")
        }
        // It can know about a lost window that the window list does not show.
        let look = desk.gatherWindows(["--dry-run"], limit: settings.time(.checkRescueTime))
        guard look.ended, look.outputIsComplete, [0, 1].contains(look.status) else {
            throw CannotCheck(reason: "gather-windows could not run. Run it with --dry-run to see why.")
        }
        let lost = Set(look.windowsPerApplication.map(\.name))
        if !lost.isEmpty { throw CannotCheck.wouldMove(try desk.printable(lost)) }
        try desk.confirmAllWereChecked(by: look)
        guard look.status == 0 else {
            throw CannotCheck(reason: "gather-windows found a problem. Run it with --dry-run to see it.")
        }
        start = try desk.allWindows()
        displays = desk.displayFrames
    }

    /// The test applications close themselves after a while, and that must not happen while windows are hidden.
    private func confirmTimeIsEnough() throws(CannotCheck) {
        let opening = settings.time(.checkManyWindowsOpen) + settings.time(.checkWindowComesIntoView)
        let moving = settings.time(.checkManyWindowsMove) * 3
        let rescuing = (settings.time(.checkRescueTime) + settings.time(.checkPauseAfterRescue)) * Self.mostRuns
        let longest = opening + moving + rescuing + parktestLimit + settings.time(.checkParktestStops)
        guard longest < settings.time(.testAppsLongestRun) else {
            throw CannotCheck(
                reason: "With these settings, the check can take \(longest.plainText), but the test applications close "
                    + "themselves after \(settings.text(.testAppsLongestRun)). Lower parking.timeHidden or "
                    + "check.parktestTime, or raise testApps.longestRun.")
        }
    }

    private var parktestLimit: Duration { settings.time(.parkingTimeHidden) + settings.time(.checkParktestTime) }

    private func confirmNotStopped() throws(CannotCheck) {
        if desk.wasStopped { throw CannotCheck(reason: "The check was stopped early.") }
    }

    private func confirmSameDisplays() throws(CannotCheck) {
        guard isSameArrangement else {
            throw CannotCheck(reason: "The displays changed, so the check ended early.")
        }
    }

    private var isSameArrangement: Bool { Set(desk.displayFrames.map(\.text)) == Set(displays.map(\.text)) }

    /// Before each step that moves windows.
    private func confirmStillReady() throws(CannotCheck) {
        try confirmNotStopped()
        try desk.confirmNoOmniWM()
        try confirmSameDisplays()
        try desk.confirmNoneIsLost(try desk.allWindows())
    }

    // MARK: 1. Opening

    private func openWindows() throws(CannotCheck) {
        desk.say(
            "\(options.windows) test windows will open now, and later all windows but those of this terminal disappear "
                + "for \(settings.time(.parkingTimeHidden).plainText) and return. This can take several minutes, and the "
                + "screens may blink. Please do not use the Mac meanwhile. Press Ctrl-C once to stop: hidden windows "
                + "return first, and then the test windows close.")
        hasOpened = true
        let screens = desk.screens.filter { !$0.isParking }
        let counts = Self.split(options.windows, into: Self.applicationCount)
        let frames = counts.indices.map { index in
            CGRect(origin: Self.place(0, on: screens[index % screens.count].usable), size: Self.windowSize)
        }
        let opened = desk.openMany(counts, at: frames, title: title)
        try confirmNotStopped()

        let numbers = Set(opened.joined())
        let isListed = try wait(.checkWindowComesIntoView) { windows in Self.inView(numbers, windows).count == options.windows }
        let listed = Self.inView(numbers, try desk.allWindows())
        let perApplication = Dictionary(grouping: listed, by: \.pid).map(\.value.count).sorted(by: >)
        guard isListed, perApplication == counts else {
            let text = "macOS lists \(listed.count) of \(options.windows) test windows, "
                + "of \(perApplication.count) of \(counts.count) applications"
            results.couldNotRun(.open, text)
            throw CannotCheck(reason: "Not every test window opened, so the check ended early.")
        }
        tests = numbers
        for (index, number) in opened.joined().enumerated() {
            let (row, column) = index.quotientAndRemainder(dividingBy: screens.count)
            places[number] = Self.place(row, on: screens[column].usable)
        }
        try spread()

        let onEach = screens.map { screen in
            (try? desk.allWindows())?.filter { tests.contains($0.number) && screen.shows($0.frame) }.count ?? 0
        }
        results.judge(
            .open, onEach.allSatisfy { $0 > 0 } || options.windows < screens.count,
            "\(options.windows) windows of \(counts.count) applications, on the displays: "
                + onEach.map { "\($0)" }.joined(separator: ", "),
            "a display has no test window")
        memory.append(("with the windows open", desk.windowSystemMemory()))
    }

    /// As evenly as possible, the larger parts first.
    static func split(_ total: Int, into parts: Int) -> [Int] {
        (0..<parts).map { total / parts + ($0 < total % parts ? 1 : 0) }
    }

    /// Wholly on the display, in rows of ten, so that macOS has no reason to move a window when displays come and go.
    static func place(_ index: Int, on usable: CGRect) -> CGPoint {
        let offset = 30
        let rowSize = 10
        func steps(_ length: CGFloat, _ window: CGFloat) -> Int { max(1, Int(length - window) / offset - 1) }
        let columns = min(rowSize, steps(usable.width, windowSize.width))
        let rows = steps(usable.height, windowSize.height)
        return CGPoint(
            x: usable.minX.rounded(.up) + CGFloat((index % columns + 1) * offset),
            y: usable.minY.rounded(.up) + CGFloat((index / columns % rows + 1) * offset))
    }

    private static func inView(_ numbers: Set<Int>, _ windows: [Window]) -> [Window] {
        windows.filter { $0.isTest && $0.isOnScreen && numbers.contains($0.number) }
    }

    /// Puts every test window in its place on the displays.
    private func spread() throws(CannotCheck) {
        try move(places) { [places] window in
            places[window.number].map { window.frame.isWithinOnePoint(of: CGRect(origin: $0, size: window.frame.size)) } == true
        } orElse: { "\($0) test windows could not be spread over the displays, so the check ended early." }
    }

    private func move(
        _ places: [Int: CGPoint], until hasArrived: @escaping (Window) -> Bool, orElse refusal: (Int) -> String
    ) throws(CannotCheck) {
        try confirmNotStopped()
        guard desk.move(places) else {
            throw CannotCheck(reason: "A test application did not answer, so the check ended early.")
        }
        func missing(_ windows: [Window]) -> Int { tests.count - Self.inView(tests, windows).count(where: hasArrived) }
        guard try !wait(.checkManyWindowsMove, until: { missing($0) == 0 }) else { return }
        throw CannotCheck(reason: refusal(missing(try desk.allWindows())))
    }

    /// Looks at the window list until it is as wanted. False if that takes too long.
    private func wait(_ limit: Setting, until isDone: ([Window]) -> Bool) throws(CannotCheck) -> Bool {
        let end = desk.now + settings.time(limit)
        while !isDone(try desk.allWindows()) {
            try confirmNotStopped()
            guard desk.now < end else { return false }
            desk.wait(settings.time(.checkPauseBetweenWindowLists))
        }
        return true
    }

    // MARK: 2. The rescue

    private func rescue() throws(CannotCheck) {
        try confirmStillReady()
        desk.say("Moving the test windows out of reach, and running gather-windows.")
        let screens = desk.screens
        guard let last = screens.filter({ !$0.isParking }).max(by: { $0.frame.maxX < $1.frame.maxX }) else {
            throw CannotCheck(reason: "No display was found.")
        }
        // Past the right edge of the display furthest to the right, where no other display can show them.
        let visibleWidth = 20.0
        var lost: [Int: CGPoint] = [:]
        for (number, place) in zip(tests.sorted(), (0..<tests.count).map { Self.place($0, on: last.usable) }) {
            lost[number] = CGPoint(x: last.frame.maxX - visibleWidth, y: place.y)
        }
        try move(lost) { screens.areOutOfReach($0.frame) } orElse: {
            "macOS did not leave \($0) test windows out of reach, so the check ended early."
        }
        let sizes = Dictionary(
            uniqueKeysWithValues: Self.inView(tests, try desk.allWindows()).map { ($0.number, $0.frame) })

        var times: [String] = []
        var runs = 0
        var left = tests.count
        while left > 0, runs < Self.mostRuns {
            runs += 1
            let failures = results.failureCount
            shownRun = nil
            defer { quoteGatherWindows(run: runs, since: failures) }
            let earlier = Self.inView(tests, try desk.allWindows()).filter { screens.areOutOfReach($0.frame) }
            let (run, after) = try gatherOnce()
            let found = Self.inView(tests, after)
            left = tests.count - found.count { !screens.areOutOfReach($0.frame) }
            times.append("run \(runs) took \(run.time)\(left > 0 ? " and left \(left)" : "")")
            let named = run.unfinishedTestWindows
            if left > 0 {
                if run.status == 0 {
                    results.failed(.rescue, "run \(runs) ended with 0, but left \(left) windows out of reach")
                    break
                }
                let silent = run.saysThatTestWindowsDidNotAnswer ? unmoved(earlier, after, screens) : 0
                if run.saysThatTestWindowsDidNotAnswer {
                    results.notes.append(
                        "Run \(runs): gather-windows did not say how many it left, because a test application did not answer.")
                }
                if named < left - silent {
                    results.failed(.rescue, "run \(runs) left \(left) windows, but gather-windows named only \(named)")
                }
            } else {
                var reasons = run.reasonsNotToBeSure
                let others = run.applicationsWithProblems.filter {
                    $0 != TestAppKind.windows.name && !$0.hasPrefix(Run.displaysChanged)
                }
                if !others.isEmpty {
                    reasons.append("a problem with \(try desk.printable(others).sorted().joined(separator: ", "))")
                }
                if named > 0 { reasons.append("\(named) test windows that it did not finish with") }
                results.judge(
                    .rescue, run.status == 0 || !reasons.isEmpty, nil,
                    "run \(runs) ended with \(run.status), although every window was back")
                if run.status != 0, !reasons.isEmpty {
                    results.notes.append(
                        "Run \(runs): every window was back, but gather-windows ended with \(run.status) because of "
                            + "\(reasons.joined(separator: ", ")).")
                }
                let resized = found.count { window in sizes[window.number].map { $0.hasSameSize(as: window.frame) } != true }
                if resized > 0 { results.failed(.rescue, "\(resized) windows came back with another size") }
            }
        }
        if left > 0 { results.failed(.rescue, "\(left) of \(tests.count) windows were still out of reach at the end") }
        let summary = "\(tests.count - left) of \(tests.count) back, \(times.joined(separator: ", "))"
        report(summary, of: "gather-windows", as: .rescue)
    }

    /// The windows of the applications of which not one window came back. One that did not answer is among them.
    private func unmoved(_ before: [Window], _ after: [Window], _ screens: [Screen]) -> Int {
        let now = Dictionary(after.map { ($0.number, $0.frame) }, uniquingKeysWith: { first, _ in first })
        return Dictionary(grouping: before, by: \.pid).values
            .filter { $0.allSatisfy { window in now[window.number].map(screens.areOutOfReach) == true } }
            .map(\.count).reduce(0, +)
    }

    /// If something was wrong with this run, also if that ended the check. One note, so that no line is left out
    /// because an earlier run printed it too.
    private func quoteGatherWindows(run number: Int, since failures: Int) {
        guard let run = shownRun, run.status != 0 || results.failureCount > failures else { return }
        let lines = run.output.split(separator: "\n").map { "  \($0)" }
        results.notes.append((["gather-windows said in run \(number):"] + lines).joined(separator: "\n"))
    }

    /// Ends the check if a window of the owner changed, because it must not run again then.
    private func gatherOnce() throws(CannotCheck) -> (Run, [Window]) {
        try confirmStillReady()
        let before = try desk.allWindows()
        let run = desk.gatherWindows([], limit: settings.time(.checkRescueTime))
        // A window can still be on its way.
        desk.wait(settings.time(.checkPauseAfterRescue))
        try confirmNotStopped()
        let after = try desk.allWindows()
        try confirmSameDisplays()
        if judgeTitles(in: run) { shownRun = run }
        let changes = ownChanges(from: before, to: after)
        for change in changes { results.failed(.rescue, change) }
        guard changes.isEmpty else {
            throw CannotCheck(reason: "A window changed that must stay as it is, so the check ended early.")
        }
        guard run.ended else {
            results.failed(.rescue, "did not finish within \(settings.text(.checkRescueTime)), and was stopped")
            throw CannotCheck(reason: "gather-windows did not finish, so the check ended early.")
        }
        guard run.outputIsComplete else {
            throw CannotCheck(reason: "The output of gather-windows did not arrive completely, so the check ended early.")
        }
        guard [0, 1].contains(run.status) else {
            throw CannotCheck(reason: "gather-windows could not run. Its exit status was \(run.status).")
        }
        return (run, after)
    }

    /// Windows of the owner that were in view and are not where they were. Small helpers come and go by themselves.
    private func ownChanges(from before: [Window], to after: [Window]) -> [String] {
        Self.changes(before.filter { !$0.isTest && $0.isOnScreen && $0.looksReal }, after)
    }

    private static func changes(_ before: [Window], _ after: [Window]) -> [String] {
        let now = Dictionary(after.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        return before.compactMap { old in
            guard let new = now[old.number], new.pid == old.pid, new.isOnScreen else {
                return "a window of \(old.application) is no longer in view"
            }
            guard !new.frame.isWithinOnePoint(of: old.frame) else { return nil }
            return "\(old.application): \(old.frame.text) to \(new.frame.text)"
        }
    }

    /// Whether the output may be shown.
    @discardableResult
    private func judgeTitles(in run: Run) -> Bool {
        toolRuns += 1
        let isPrivate = !run.output.contains(title) && !run.output.contains("safe to close")
        results.judge(.titles, isPrivate, nil, "a title was printed by run \(toolRuns)")
        results.replace(.titles, "no title in the output of \(toolRuns) \(toolRuns == 1 ? "run" : "runs")")
        return isPrivate
    }

    // MARK: 3. Hiding

    private func hide() throws(CannotCheck) {
        try confirmStillReady()
        desk.say("Spreading the test windows over the displays, and running parktest apps --all --put-back.")
        try spread()
        try confirmStillReady()
        // Of any size, because parktest also hides small ordinary windows.
        let before = try desk.allWindows().filter { $0.isOnScreen && $0.alpha > 0 && !$0.frame.isEmpty }
        var watch = HideWatch(before: before)
        var memoryWhileHidden: Int?
        var wasMeasured = false
        let result = desk.parktest(["apps", "--all", "--put-back"], limit: parktestLimit) {
            guard let windows = desk.windows() else { return }
            watch.note(windows, physical: desk.physicalDisplays, parking: desk.parkingDisplay, at: desk.now)
            guard !wasMeasured, watch.hidden.isSuperset(of: tests) else { return }
            wasMeasured = true
            memoryWhileHidden = desk.windowSystemMemory()
        }
        memory.append(("while they were hidden", memoryWhileHidden))
        if judgeTitles(in: result.run) {
            let lines = result.run.linesWithoutGoodNews
            if !lines.isEmpty { results.notes += ["parktest said:"] + lines.map { "  \($0)" } }
        }
        if result.wasAskedToStop {
            results.failed(.hide, "took longer than \(parktestLimit.plainText), so it was asked to stop")
        }
        guard !result.isStillRunning else {
            results.failed(.hide, "parktest did not end after it was asked to stop")
            results.notes.append(
                "parktest is still running, and was not ended by force. Wait until it ends, and then run parktest restore.")
            throw CannotCheck(reason: "parktest did not end, so the check ended early.")
        }
        // Even after Ctrl-C, the windows must be back.
        desk.wait(settings.time(.checkPauseAfterRescue))
        try judgeReturn(before, watch)
        try confirmNotStopped()
        try judgeHiding(result.run, watch)
    }

    private func judgeReturn(_ before: [Window], _ watch: HideWatch) throws(CannotCheck) {
        let after = try desk.allWindows()
        // Ctrl-C closes the test windows, so they prove nothing then. Any other window is judged at the end.
        let changes = Self.changes(
            before.filter { watch.hidden.contains($0.number) && (!$0.isTest || !desk.wasStopped) }, after)
        guard !changes.isEmpty else { return }
        results.failed(.hide, "\(changes.count) \(changes.count == 1 ? "window" : "windows") did not return")
        results.notes += ["Did not return to within 1 point:"] + changes.map { "  \($0)" }
    }

    private func judgeHiding(_ run: Run, _ watch: HideWatch) throws(CannotCheck) {
        guard [0, 1].contains(run.status) else {
            let text = "parktest ended with exit status \(run.status)"
            // With 2, it refused to start or was cut short, for example by a change of the displays.
            if run.status == 2 { results.couldNotRun(.hide, text) } else { results.failed(.hide, text) }
            throw CannotCheck(reason: "parktest did not finish its test, so the check ended early.")
        }
        let hiddenTests = watch.hidden.intersection(tests).count
        if hiddenTests < tests.count {
            results.failed(.hide, "only \(hiddenTests) of \(tests.count) test windows were hidden at the same time")
        }
        // It alone knows which windows of the owner it can hide. It must then hide as many as it says.
        if let chosen = run.windowsToHide {
            if watch.hidden.count < chosen {
                results.failed(.hide, "parktest chose \(chosen) windows, but only \(watch.hidden.count) were hidden at the same time")
            }
        } else {
            results.failed(.hide, "parktest did not say how many windows it hides")
        }
        if !watch.stayedHidden(for: settings.time(.parkingTimeHidden)) {
            results.failed(.hide, "not all of them stayed hidden for \(settings.time(.parkingTimeHidden).plainText)")
        }
        func text(_ time: Duration?) -> String { time.map { Run.text($0.inSeconds) } ?? "a time that was not measured" }
        let summary = "\(watch.hidden.count) windows, \(hiddenTests) of them test windows, hidden in "
            + "\(text(watch.timeToHide)) and returned in \(text(watch.timeToReturn))"
        report("\(summary), \(run.time) in all", of: "parktest", as: .hide)
    }

    /// At once, and at the end too, also if the criterion failed.
    private func report(_ summary: String, of tool: String, as criterion: ManyCriterion) {
        desk.say("\(tool): \(summary).")
        results.measured(criterion, summary)
        if results.hasFailed(criterion) { results.notes.append("\(tool): \(summary)") }
    }

    // MARK: 4. Waiting for the crash test

    private func keepOpen() {
        var lines = results.report(stoppedBecause: nil, without: .leave).lines
        lines.append(
            "The test windows stay open for the crash test, for \(settings.time(.testAppsLongestRun).plainText) after they "
                + "opened at most. Follow the steps in the README in another window of this terminal application. Press "
                + "Ctrl-C here when parktest restore has ended.")
        desk.say(lines.joined(separator: "\n"))
        var isInPlace: Int?
        while !desk.wasStopped {
            let windows = desk.windows() ?? []
            // Ctrl-C can close some of them during this look.
            if desk.wasStopped { break }
            let listed = Self.inView(tests, windows)
            // They closed themselves, or somebody closed them. A window on its way can be out of view for a moment.
            if !windows.isEmpty, !windows.contains(where: { tests.contains($0.number) }) {
                results.notes.append("The test windows were closed before Ctrl-C.")
                break
            }
            isInPlace = listed.count { window in
                places[window.number].map {
                    window.frame.isWithinOnePoint(of: CGRect(origin: $0, size: Self.windowSize))
                } == true
            }
            desk.wait(settings.time(.checkPauseBetweenWindowLists))
        }
        if let isInPlace {
            results.notes.append("Before they closed, \(isInPlace) of \(tests.count) test windows were in their places.")
        }
    }

    // MARK: 5. The end

    private func judgeTheEnd() {
        let end = desk.now + settings.time(.checkWindowCloses)
        func areAllClosed() -> Bool {
            !desk.testApplicationIsRunning && desk.windows()?.contains(where: \.isTest) == false
                && desk.parkingDisplay == nil && isSameArrangement
        }
        while !areAllClosed(), desk.now < end { desk.wait(settings.time(.checkPauseBetweenWindowLists)) }

        guard let windows = desk.windows() else { return results.couldNotRun(.leave, "macOS gave no window list") }
        let left = windows.count(where: \.isTest)
        if left > 0 { results.failed(.leave, "\(left) test windows are still listed") }
        if desk.testApplicationIsRunning { results.failed(.leave, "a test application is still running") }
        if desk.parkingDisplay != nil { results.failed(.leave, "the parking display is still there") }
        if desk.parkingDisplay == nil, !isSameArrangement {
            results.failed(.leave, "the physical displays are not where they were. Run parktest plan to see them")
        }
        for change in ownChanges(from: start, to: windows) { results.failed(.leave, change) }
        let own = start.count { !$0.isTest && $0.isOnScreen && $0.looksReal }
        results.measured(
            .leave, "no test window is left, the parking display is gone, and \(displays.count) displays and "
                + "\(own) other windows are where they were")
        if desk.parktestHasSavedPositions {
            results.notes.append("parktest still has saved positions. Run parktest restore.")
        }
    }

    private func megabytes(_ bytes: Int) -> String { "\(bytes / 1_048_576) MB" }
}

extension Run {
    /// How many test windows `gather-windows` says it has not dealt with, in any of its ways to say so.
    var unfinishedTestWindows: Int {
        let name = TestAppKind.windows.name
        var total = 0
        var isUnfinished = false
        for line in output.split(separator: "\n") {
            if line.hasPrefix("  ") {
                if isUnfinished, line.hasPrefix("  \(name): ") { total += Int(line.dropFirst(name.count + 4)) ?? 0 }
            } else {
                // "Moved 3 windows to the main display:" lists those that are back.
                isUnfinished = !line.hasPrefix("Moved") || line.contains("but not wholly")
                if line.hasPrefix(name) {
                    total += line.dropFirst(name.count).split(separator: " ").lazy.compactMap { Int($0) }.first ?? 0
                }
            }
        }
        return total
    }

    static let displaysChanged = "The displays changed during this run"

    var saysThatTestWindowsDidNotAnswer: Bool { output.contains("\(TestAppKind.windows.name) did not answer") }

    /// Why `gather-windows` can give 1 although no window is out of reach.
    var reasonsNotToBeSure: [String] {
        (saysThatTestWindowsDidNotAnswer ? ["a test application that did not answer"] : [])
            + (output.contains("macOS gave no complete window list") ? ["an incomplete window list from macOS"] : [])
            + (output.contains(Self.displaysChanged) ? ["displays that changed for a moment"] : [])
    }

    /// The number in "Hiding 214 windows for 20 seconds."
    var windowsToHide: Int? {
        output.split(separator: "\n").first { $0.hasPrefix("Hiding ") }?.split(separator: " ").dropFirst().first
            .flatMap { Int($0) }
    }

    /// The output of `parktest` without its progress, its questions and the lines that say that a window or a
    /// display is as it should be.
    var linesWithoutGoodNews: [String] {
        let progress = ["Adding the parking display", "Hiding ", "Watching for windows", "1. ", "2. ", "3. ", "Parking display: "]
        return output.split(separator: "\n").map(String.init).filter { line in
            !progress.contains { line.hasPrefix($0) }
                && !(line.hasPrefix("  ") && line.contains(": yes") && !line.contains("On the way back"))
        }
    }
}
