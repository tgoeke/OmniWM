import CoreGraphics
import OmniSpaceParkSettings
import TestAppCore

/// The numbers are those of the acceptance criteria in story S1.09. The crash, 4, is made by hand, and only with
/// `--keep-open`. 7 is about the order of the runs.
enum ManyCriterion: Int, Judged {
    case open = 1, rescue, hide, crash, leave, memory
    case titles = 8

    var name: String {
        switch self {
        case .open: "Many test windows are open, on every display"
        case .rescue: "gather-windows brings them all back"
        case .hide: "parktest hides and returns every window"
        case .crash: "parktest restore returns them all after a crash"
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
    private static let whileHidden = "while they were hidden"

    private let desk: any CrowdedDesk
    private let options: ManyOptions
    private let title: String
    private let settings: Settings
    private var results = Results<ManyCriterion>()
    private var hasOpened = false
    private var displays: [DisplayState] = []
    /// The owner's windows, before anything ran.
    private var start: [Window] = []
    /// Windows of the owner that kept moving themselves after `parktest` had returned them, where they were then.
    private var movedThemselves: [Window] = []
    /// Every window right before somebody started `parktest` by hand for the crash test. Nil if nobody did.
    private var beforeCrashTest: [Window]?
    private var tests: Set<Int> = []
    /// Where the test windows are on the displays.
    private var places: [Int: CGPoint] = [:]
    private var memory: [(when: String, bytes: Int?)] = []
    private var toolRuns = 0
    /// Every name that the tools may print.
    private var names: Set<String> = []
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
        if check.hasOpened || check.results.hasFailure {
            check.judgeMemory()
            check.judgeTheEnd()
            report = check.results.report(stoppedBecause: reason, without: options.keepOpen ? [] : [.crash])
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
        judgeMemory()
    }

    private func judgeMemory() {
        guard !results.isFinished(.memory) else { return }
        results.finish(.memory)
        let text = memory.map { "\($0.when) \($0.bytes.map(megabytes) ?? "not measured")" }.joined(separator: ", ")
        if memory.last?.when == Self.whileHidden, memory.allSatisfy({ $0.bytes != nil }) {
            results.measured(.memory, text)
        } else {
            results.couldNotRun(.memory, memory.isEmpty ? "not measured" : text)
        }
    }

    // MARK: Before anything opens

    private func confirmReady() throws(CannotCheck) {
        // Any other advice could close a window that restore can still return.
        guard let isSaved = desk.parktestHasSavedPositions else {
            throw CannotCheck(reason: "It is not known whether an earlier parktest left saved positions. To see why, run:\n\(restoreCommand)")
        }
        if isSaved { throw CannotCheck(reason: "An earlier parktest left saved positions. First run:\n\(restoreCommand)") }
        try confirmTimeIsEnough()
        _ = try desk.confirmReady()
        let windows = try desk.allWindows()
        try confirmTerminalStays(windows)
        start = ownWindows(in: windows)
        displays = desk.displayStates
        guard displays.allSatisfy({ $0.mode != nil }) else {
            throw CannotCheck(reason: "macOS did not give the resolution of every display. Try again.")
        }
        guard try lookFirst().status == 0 else {
            throw CannotCheck(reason: "gather-windows found a problem. Run it with --dry-run to see it.")
        }
    }

    /// Lets `gather-windows` say what it would move, and refuses if that is not only test windows. It can know about
    /// a lost window that the window list does not show.
    @discardableResult
    private func lookFirst() throws(CannotCheck) -> Run {
        let (look, _) = try gather(["--dry-run"])
        let others = Set(look.windowsPerApplication.map(\.name)).subtracting([TestAppKind.windows.name])
        if !others.isEmpty { throw CannotCheck.wouldMove(try desk.printable(others)) }
        try desk.confirmAllWereChecked(by: look)
        return look
    }

    /// The test applications close themselves after a while, and that must not happen while windows are hidden.
    private func confirmTimeIsEnough() throws(CannotCheck) {
        let opening = settings.time(.checkManyWindowsOpen) + settings.time(.checkWindowComesIntoView)
        let moving = settings.time(.checkManyWindowsMove) * 3
        // Each rescue comes after a dry run.
        let once = settings.time(.checkRescueTime) + settings.time(.checkPauseAfterRescue)
        let rescuing = (once + once) * Self.mostRuns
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
        guard desk.parkingDisplay == nil, displayChanges.isEmpty else {
            throw CannotCheck(reason: "The displays changed, so the check ended early.")
        }
    }

    private var displayChanges: [String] { desk.displayStates.changes(since: displays) }

    /// Before each step that moves windows.
    private func confirmStillReady() throws(CannotCheck) {
        try confirmNotStopped()
        try desk.confirmNoWindowManager()
        try confirmSameDisplays()
        let windows = try desk.allWindows()
        try desk.confirmNoneIsLost(windows)
        try confirmTerminalStays(windows)
    }

    /// macOS moves a window that is not wholly on one display when the parking display comes or goes. `parktest`
    /// leaves those of the terminal application alone, so it would not return them.
    private func confirmTerminalStays(_ windows: [Window]) throws(CannotCheck) {
        let terminal = try terminalPid()
        try refuse(windows.filter { $0.pid == terminal && isCrossing($0) })
    }

    /// The same for all others that `parktest` leaves alone, such as dialogs and panels. What the application does
    /// not report as its window, such as an overlay, is nothing that somebody could move.
    private func confirmOthersStay(_ windows: [Window]) throws(CannotCheck) {
        try refuse(windows.filter { isCrossing($0) && desk.reportedWindows(of: $0.pid)?.contains($0.number) != false })
    }

    private func isCrossing(_ window: Window) -> Bool {
        window.isOnScreen && window.canBeSeen
            && !desk.physicalDisplays.contains { $0.insetBy(dx: -1, dy: -1).contains(window.frame) }
    }

    private func refuse(_ crossing: [Window]) throws(CannotCheck) {
        guard crossing.isEmpty else {
            throw CannotCheck(
                reason: "Not wholly on one display: \(crossing.map { "\($0.label), \($0.frame.text)" }.joined(separator: "; ")). "
                    + "macOS would move it, and parktest would not return it. Move it wholly onto one display, then run "
                    + "this again.")
        }
    }

    private func terminalPid() throws(CannotCheck) -> Int32 {
        guard let pid = desk.terminalPid else {
            throw CannotCheck(reason: "The application that runs this command was not found, so its windows are not known.")
        }
        return pid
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
        results.finish(.open)
    }

    /// As evenly as possible, the larger parts first.
    static func split(_ total: Int, into parts: Int) -> [Int] {
        (0..<parts).map { total / parts + ($0 < total % parts ? 1 : 0) }
    }

    /// Wholly on the display, in rows of ten, so that macOS has no reason to move a window when displays come and go.
    static func place(_ index: Int, on usable: CGRect) -> CGPoint {
        let offset = 30
        let rowSize = 10
        func steps(_ length: CGFloat, _ window: CGFloat) -> Int {
            max(1, (Int(exactly: ((length - window) / CGFloat(offset)).rounded(.down)) ?? 1) - 1)
        }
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
            try confirmStillReady()
            try lookFirst()
            let earlier = Self.inView(tests, try desk.allWindows()).filter { screens.areOutOfReach($0.frame) }
            try confirmStillReady()
            let (run, after) = try gather([])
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
        results.finish(.rescue)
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
        let lines = sort(run).known.map { "  \($0)" }
        results.notes.append((["gather-windows said in run \(number):"] + lines).joined(separator: "\n"))
    }

    /// Ends the check if a window of the owner changed, because it must not run again then.
    private func gather(_ arguments: [String]) throws(CannotCheck) -> (Run, [Window]) {
        let all = try desk.allWindows()
        let before = ownWindows(in: all)
        // Not open, but it can open at any moment, and then a run that moves windows can move it.
        let closed = all.filter { !$0.isTest && $0.canBeSeen && !$0.isMenuBar && !before.contains($0) }
        let run = desk.gatherWindows(arguments, limit: settings.time(.checkRescueTime))
        // A window can still be on its way.
        desk.wait(settings.time(.checkPauseAfterRescue))
        try confirmNotStopped()
        let after = try desk.allWindows()
        try confirmSameDisplays()
        note(all + after)
        if judgeTitles(in: run), arguments.isEmpty { shownRun = run }
        let closedNumbers = Set(closed.map(\.number))
        let opened = after.filter { $0.isOnScreen && closedNumbers.contains($0.number) }
        let isDryRun = arguments.contains("--dry-run")
        // Its application opened it, so its place now is the one to keep.
        if isDryRun { start = start.filter { old in !opened.contains { $0.number == old.number } } + opened }
        let openedNumbers = Set(isDryRun ? [] : opened.map(\.number))
        let changes = Self.changes(before + closed.filter { openedNumbers.contains($0.number) }, after)
        for change in changes { results.failed(.rescue, change) }
        guard changes.isEmpty else {
            throw CannotCheck(
                reason: "gather-windows changed a window that must stay as it is, so the check ended early. Its old place "
                    + "and size are above. Put it back by hand.")
        }
        guard run.ended else {
            results.failed(.rescue, "did not finish within \(settings.text(.checkRescueTime)), and was stopped")
            throw CannotCheck(reason: "gather-windows did not finish, so the check ended early.")
        }
        guard run.outputIsComplete else {
            throw CannotCheck(reason: "The output of gather-windows did not arrive completely, so the check ended early.")
        }
        guard [0, 1].contains(run.status) else {
            throw CannotCheck(
                reason: "gather-windows could not run. Its exit status was \(run.status). Run it with --dry-run to see why.")
        }
        return (run, after)
    }

    /// The windows of the owner that must stay where they are: all that are in view, and those that are
    /// open on another Space, small ones too. macOS also lists closed windows, tabs and helpers, which can be anywhere.
    private func ownWindows(in windows: [Window]) -> [Window] {
        windows.filter {
            !$0.isTest && $0.canBeSeen && ($0.isOnScreen || !$0.isMenuBar && desk.isOpen($0))
        }
    }

    /// Says enough about each window to find it and put it back.
    private static func changes(
        _ before: [Window], _ after: [Window], evenGoneSmallOnes: Bool = false
    ) -> [String] {
        let now = Dictionary(after.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        return before.compactMap { old in
            guard let new = now[old.number], new.pid == old.pid, new.isOnScreen || !old.isOnScreen else {
                // Small helpers come and go by themselves.
                return old.looksReal || evenGoneSmallOnes ? "\(old.label): \(old.frame.text), and no longer in view" : nil
            }
            guard !new.frame.isWithinOnePoint(of: old.frame) else { return nil }
            return "\(old.label): \(old.frame.text) to \(new.frame.text)"
        }
    }

    /// The names in the window list come from macOS too, also those of an application that soon ends.
    private func note(_ windows: [Window]) { names.formUnion(windows.map(\.application)) }

    /// Whether the output may be shown, except for lines that are not known.
    private func judgeTitles(in run: Run) -> Bool {
        toolRuns += 1
        let isPrivate = !run.output.contains(title) && !run.output.contains("safe to close")
        results.judge(.titles, isPrivate, nil, "a title was printed by run \(toolRuns)")
        results.replace(.titles, "no title in the output of \(toolRuns) \(toolRuns == 1 ? "run" : "runs")")
        let count = sort(run).unknownCount
        if isPrivate, count > 0 {
            results.couldNotRun(
                .titles, "run \(toolRuns) printed \(count) \(count == 1 ? "line" : "lines") that this check does not know. "
                    + "They are not shown, because there could be a title in them")
        }
        return isPrivate
    }

    private func sort(_ run: Run) -> (known: [String], unknownCount: Int) {
        // An application can have started or ended meanwhile.
        names.formUnion(desk.printableNames)
        let lines = run.output.split(separator: "\n").map(String.init)
        let known = KnownLines(names: names, lines: settings.changes(for: .parktest))
        let shown = lines.filter(known.contains)
        return (shown, lines.count - shown.count)
    }

    // MARK: 3. Hiding

    private func hide() throws(CannotCheck) {
        try confirmStillReady()
        desk.say("Spreading the test windows over the displays, and running parktest apps --all --put-back.")
        try spread()
        try confirmStillReady()
        // Of any size, because parktest also hides small ordinary windows.
        let listed = try desk.allWindows()
        note(listed)
        let before = listed.filter { $0.isOnScreen && $0.alpha > 0 && !$0.frame.isEmpty }
        let wanted = try windowsToHide(before)
        try confirmOthersStay(before.filter { !wanted.contains($0.number) })
        var watch = HideWatch(before: before, wanted: wanted)
        func look() {
            guard let windows = desk.windows() else { return }
            note(windows)
            watch.note(windows, physical: desk.physicalDisplays, parking: desk.parkingDisplay, at: desk.now)
        }
        look()
        var memoryWhileHidden: Int?
        var wasMeasured = false
        let result = desk.parktest(["apps", "--all", "--put-back"], limit: parktestLimit) {
            look()
            guard !wasMeasured, watch.hidden.isSuperset(of: tests) else { return }
            wasMeasured = true
            memoryWhileHidden = desk.windowSystemMemory()
        } stillRuns: {
            desk.say(pending(watch.hiddenNow))
        }
        // It can end between two looks.
        look()
        memory.append((Self.whileHidden, memoryWhileHidden))
        if judgeTitles(in: result.run) {
            let lines = sort(result.run).known.filter { !Run.isGoodNews($0) }
            if !lines.isEmpty { results.notes += ["parktest said:"] + lines.map { "  \(withCommand($0))" } }
        }
        if result.wasAskedToStop {
            results.failed(.hide, "took longer than \(parktestLimit.plainText), so it was asked to stop")
        }
        if result.stoppedLate {
            results.failed(
                .hide, "took longer than \(settings.time(.checkParktestStops).plainText) to end after it was asked to stop")
        }
        // Even after Ctrl-C, the windows must be back.
        desk.wait(settings.time(.checkPauseAfterRescue))
        look()
        try judgeReturn(before.filter { wanted.contains($0.number) }, watch, sort(result.run).known)
        try confirmNotStopped()
        try judgeHiding(result.run, watch, before)
        results.finish(.hide)
    }

    /// Found without `parktest`, which could overlook a window: the ordinary windows in view, except those of the
    /// terminal application.
    private func windowsToHide(_ windows: [Window]) throws(CannotCheck) -> Set<Int> {
        let terminal = try terminalPid()
        let screens = desk.screens
        let own = windows.filter { !$0.isTest && $0.pid != terminal && screens.haveInView($0.frame) }
        var wanted = tests
        for (pid, windows) in Dictionary(grouping: own, by: \.pid) {
            guard let ordinary = desk.ordinaryWindows(of: pid) else {
                throw CannotCheck(
                    reason: "\(windows[0].application) did not say which windows it has. Wait for it or quit it, then run "
                        + "this again.")
            }
            // Like parktest, only those that macOS and the application put at the same place.
            wanted.formUnion(windows.filter { ordinary[$0.number]?.isWithinOnePoint(of: $0.frame) == true }.map(\.number))
        }
        return wanted
    }

    private func pending(_ hidden: Int) -> String {
        "parktest still runs, and is never ended by force. \(hidden) \(hidden == 1 ? "window is" : "windows are") still "
            + "hidden\(desk.parkingDisplay == nil ? "" : ", and the parking display is still there"). This check goes on "
            + "waiting for it and keeps the test windows open. If nothing changes any more, end parktest yourself: run "
            + "pkill -9 -x parktest in another window of this terminal application. When this check has ended, run:\n"
            + restoreCommand
    }

    /// On a line of its own, so that it can be pasted.
    private var restoreCommand: String { "  \(desk.restoreCommand)" }

    /// `parktest` does not know whether it is installed, so its own advice may not work as it stands.
    private func withCommand(_ line: String) -> String {
        line.replacing("Run parktest restore", with: "Run \(desk.restoreCommand)")
    }

    private func judgeReturn(_ wanted: [Window], _ watch: HideWatch, _ said: [String]) throws(CannotCheck) {
        let after = try desk.allWindows()
        // Ctrl-C closes the test windows, so they prove nothing then. Any other window is judged at the end.
        let returning = wanted.filter { watch.hidden.contains($0.number) && (!$0.isTest || !desk.wasStopped) }
        var moves = said.compactMap(SelfMove.init)
        for old in returning where !old.isTest {
            guard let new = after.first(where: { $0.number == old.number && $0.pid == old.pid }),
                !new.frame.isWithinOnePoint(of: old.frame), isWhollyInView(new),
                let move = moves.firstIndex(where: { $0.isAbout(new) })
            else { continue }
            // One line is about one window.
            moves.remove(at: move)
            movedThemselves.append(new)
        }
        let changes = Self.changes(
            returning.filter { old in !movedThemselves.contains { $0.number == old.number } }, after,
            evenGoneSmallOnes: true)
        guard !changes.isEmpty else { return }
        results.failed(.hide, "\(changes.count) \(changes.count == 1 ? "window" : "windows") did not return")
        results.notes += ["Did not return to within 1 point:"] + changes.map { "  \($0)" }
    }

    private func isWhollyInView(_ window: Window) -> Bool {
        window.isOnScreen && window.canBeSeen && window.frame.isWhollyOn(desk.physicalDisplays)
    }

    private static func text(movedFrom old: [Window], to new: [Window]) -> String {
        changes(old.filter { old in new.contains { $0.number == old.number } }, new)
            .map { "; \($0), moved itself, and is in view" }.joined()
    }

    private func judgeHiding(_ run: Run, _ watch: HideWatch, _ before: [Window]) throws(CannotCheck) {
        guard [0, 1].contains(run.status) else {
            let text = "parktest ended with exit status \(run.status)"
            // With 2, it refused to start or was cut short, for example by a change of the displays.
            if run.status == 2 { results.couldNotRun(.hide, text) } else { results.failed(.hide, text) }
            throw CannotCheck(reason: "parktest did not finish its test, so the check ended early.")
        }
        let missing = watch.wanted.subtracting(watch.hidden)
        if !missing.isEmpty {
            results.failed(.hide, "only \(watch.hidden.count) of \(watch.wanted.count) windows were hidden at the same time")
            results.notes += ["Not hidden together with the others:"]
                + before.filter { missing.contains($0.number) }.map { "  \($0.label): \($0.frame.text)" }
        }

        let time = settings.time(.parkingTimeHidden)
        let hidden = watch.timeHidden
        if !watch.stayedTogether || hidden.upperBound < time {
            results.failed(.hide, "not all of them stayed hidden for \(time.plainText)")
        } else if hidden.lowerBound < time, hidden.upperBound - hidden.lowerBound > time / 10 {
            results.couldNotRun(
                .hide, "the looks at the windows were too far apart to say whether they were hidden for \(time.plainText)")
        }
        let timeToReturn = watch.timeToReturn(without: Set(movedThemselves.map(\.number)))
        if watch.timeToHide == nil || timeToReturn == nil {
            results.couldNotRun(.hide, "not every time could be measured")
        }
        func text(_ time: Duration?) -> String { time.map { Run.text($0.inSeconds) } ?? "a time that was not measured" }
        let summary = "\(watch.hidden.count) windows, \(watch.hidden.intersection(tests).count) of them test windows, hidden in "
            + "\(text(watch.timeToHide)) and returned in \(text(timeToReturn))"
        let moved = Self.text(movedFrom: before, to: movedThemselves)
        report("\(summary), \(run.time) in all\(moved)", of: "parktest", as: .hide)
    }

    /// At once, and at the end too, also if the criterion failed.
    private func report(_ summary: String, of tool: String, as criterion: ManyCriterion) {
        desk.say("\(tool): \(summary).")
        results.measured(criterion, summary)
        if results.hasFailed(criterion) { results.notes.append("\(tool): \(summary)") }
    }

    // MARK: 4. Waiting for the crash test

    private func keepOpen() {
        var lines = results.report(stoppedBecause: nil, without: [.crash, .leave]).lines
        lines.append(
            "The test windows stay open for the crash test, for \(settings.time(.testAppsLongestRun).plainText) after they "
                + "opened at most. Follow the steps in docs/testing.md in another window of this terminal application. Lines "
                + "here say when to end parktest by force, and then which command returns the windows. Press Ctrl-C here when that has ended.")
        desk.say(lines.joined(separator: "\n"))
        // The last look comes before Ctrl-C closes the first test window.
        var last: [Window] = []
        var isLastCurrent = false
        /// The test windows before a parktest was started by hand.
        var home: [Window] = []
        var all: [Window] = []
        var watch = CrashWatch()
        var saidAllHidden = false
        while !desk.wasStopped {
            let windows = desk.windows() ?? []
            let (parking, physical) = (desk.parkingDisplay, desk.physicalDisplays)
            // After the windows, so that a parktest that still runs was running when they were read.
            let running = desk.parktestPids
            // Ctrl-C can close some of them during this look.
            if desk.wasStopped { break }
            isLastCurrent = !windows.isEmpty
            if isLastCurrent {
                last = windows.filter { tests.contains($0.number) }
                // They closed themselves, or somebody closed them.
                if last.isEmpty { break }
                let hidden = last.count { $0.isOnScreen && $0.frame.isHidden(on: parking, physical) }
                if watch.note(hidden: hidden, running: running) {
                    desk.say("The crash was seen: parktest was ended by force. Now run:\n\(restoreCommand)")
                }
                if running == [] { saidAllHidden = false }
                if hidden == tests.count, running?.isEmpty == false, !saidAllHidden {
                    saidAllHidden = true
                    desk.say("All \(hidden) test windows are hidden. You can end parktest by force now.")
                }
                if running == [], !watch.hasCrashed, last.count(where: \.isOnScreen) == tests.count {
                    home = last
                    // Not after a parktest that ended normally, because it can have left a window somewhere else.
                    if watch.mostHidden == 0 { all = windows }
                }
            } else {
                _ = watch.note(hidden: nil, running: running)
            }
            desk.wait(settings.time(.checkPauseBetweenWindowLists))
        }
        if watch.mostHidden > 0 { beforeCrashTest = all }
        judgeCrash(last, isCurrent: isLastCurrent, home: home, watch)
    }

    private func judgeCrash(_ last: [Window], isCurrent: Bool, home: [Window], _ watch: CrashWatch) {
        results.finish(.crash)
        guard isCurrent else {
            return results.couldNotRun(.crash, "macOS gave no window list at the last look before Ctrl-C")
        }
        guard last.count == tests.count else {
            return results.couldNotRun(.crash, "\(tests.count - last.count) test windows were closed before Ctrl-C")
        }
        guard watch.hasCrashed, !home.isEmpty else {
            return results.couldNotRun(.crash, "parktest was not seen to be ended by force while it hid test windows")
        }
        if watch.mostHidden < tests.count {
            results.failed(.crash, "only \(watch.mostHidden) of \(tests.count) test windows were hidden before the crash")
        }
        switch desk.parktestHasSavedPositions {
        case false: break
        case true: results.failed(.crash, "parktest still has saved positions, so parktest restore did not return every window")
        case nil: results.couldNotRun(.crash, "it is not known whether parktest still has saved positions")
        }
        let away = Self.changes(home, last, evenGoneSmallOnes: true)
        if !away.isEmpty { results.notes += ["Not in their places before Ctrl-C:"] + away.map { "  \($0)" } }
        let text = "\(tests.count - away.count) of \(tests.count) test windows were in their places before Ctrl-C"
        results.judge(.crash, away.isEmpty, text, text)
    }

    // MARK: 5. The end

    private func judgeTheEnd() {
        results.finish(.leave)
        let end = desk.now + settings.time(.checkWindowCloses)
        func areAllClosed() -> Bool {
            !desk.testApplicationIsRunning && desk.windows()?.contains(where: \.isTest) == false
                && desk.parkingDisplay == nil && displayChanges.isEmpty
        }
        while !areAllClosed(), desk.now < end { desk.wait(settings.time(.checkPauseBetweenWindowLists)) }

        switch desk.parktestHasSavedPositions {
        case false: break
        case true: results.notes.append("parktest still has saved positions. Run:\n\(restoreCommand)")
        case nil: results.notes.append("It is not known whether parktest still has saved positions. To see it, run:\n\(restoreCommand)")
        }
        guard let windows = desk.windows() else { return results.couldNotRun(.leave, "macOS gave no window list") }
        let left = windows.count(where: \.isTest)
        if left > 0 { results.failed(.leave, "\(left) test windows are still listed") }
        if desk.testApplicationIsRunning { results.failed(.leave, "a test application is still running") }
        if desk.parkingDisplay != nil { results.failed(.leave, "the parking display is still there") }
        for change in displayChanges { results.failed(.leave, change) }
        if desk.displayStates.contains(where: { $0.mode == nil }) {
            results.couldNotRun(.leave, "macOS did not give the resolution of every display")
        }
        var excused = windows.filter { window in
            isWhollyInView(window) && movedThemselves.contains { $0.number == window.number && $0.pid == window.pid }
        }
        let earlier = beforeCrashTest ?? movedThemselves
        let elsewhere = excused.filter { window in
            !earlier.contains { $0.number == window.number && $0.pid == window.pid && $0.frame.isWithinOnePoint(of: window.frame) }
                // One that is where it was at the start needs no excuse.
                && !start.contains { $0.number == window.number && $0.frame.isWithinOnePoint(of: window.frame) }
        }
        if beforeCrashTest == nil {
            excused.removeAll { window in elsewhere.contains { $0.number == window.number } }
        } else {
            for window in elsewhere {
                let old = earlier.first { $0.number == window.number && $0.pid == window.pid }?.frame.text ?? "an unknown place"
                results.couldNotRun(
                    .leave, "\(window.label): \(old) before the crash test to \(window.frame.text). Compare this with the line "
                        + "\"moved its window \(window.number) back by itself\" that parktest restore printed")
            }
        }
        let others = start.filter { old in !excused.contains { $0.number == old.number } }
        for change in Self.changes(others, windows) { results.failed(.leave, change) }
        results.measured(
            .leave, "no test window is left, the parking display is gone, and \(displays.count) displays and "
                + "\(others.count) other windows are where they were"
                + Self.text(movedFrom: start, to: excused.filter { window in !elsewhere.contains { $0.number == window.number } }))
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

    /// The progress and the questions of `parktest`, and the lines that say that a window or a display is as it
    /// should be.
    static func isGoodNews(_ line: String) -> Bool {
        let progress = ["Adding the parking display", "Hiding ", "Watching for windows", "1. ", "2. ", "3. ", "Parking display: "]
        return progress.contains { line.hasPrefix($0) }
            || line.hasPrefix("  ") && line.contains(": yes") && !line.contains("On the way back")
    }
}
