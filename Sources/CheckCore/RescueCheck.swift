import CoreGraphics
import OmniparkSettings
import TestAppCore

/// Loses test windows, runs `gather-windows` and judges what happened.
@MainActor public struct RescueCheck {
    private static let freshSize = CGSize(width: 420, height: 300)

    private struct CannotCheck: Error {
        var reason: String
    }

    private struct Pass {
        var dryRun: Run
        var real: Run
        var after: [Window]
    }

    private let desk: any Desk
    private let title: String
    private let settings: Settings
    private var results = Results()
    private var hasOpened = false
    /// Test windows that must be left alone, and in which state they are. Some would be moved if they were not
    /// hidden, and there is another number of each kind, so that mixed up counts are noticed.
    private var skipped: [Int: TestWindow] = [:]
    /// The answer before any of them was open.
    private var atStart: Run?
    private var runs = 0
    private let displays: Set<String>

    /// `marker` must be a text that appears nowhere else.
    public static func run(on desk: any Desk, withFullscreen: Bool, marker: String, settings: Settings) -> CheckReport {
        var check = RescueCheck(desk: desk, title: marker, settings: settings)
        var reason: String?
        do throws(CannotCheck) {
            try check.checkEverything(withFullscreen: withFullscreen)
        } catch {
            reason = error.reason
        }
        desk.closeAll()
        var report: CheckReport
        if let reason, !check.hasOpened, !check.results.hasFailure {
            report = CheckReport(lines: [reason, "No test window was opened and nothing was moved."], status: 2)
        } else {
            report = check.results.report(stoppedBecause: reason)
        }
        // A changed time can be the reason why nothing was opened.
        report.lines += settings.changes(for: .check)
        return report
    }

    private init(desk: any Desk, title: String, settings: Settings) {
        self.desk = desk
        self.title = title
        self.settings = settings
        displays = Self.displays(of: desk)
    }

    private static func displays(of desk: any Desk) -> Set<String> { Set(desk.displayFrames.map(\.text)) }

    private mutating func checkEverything(withFullscreen: Bool) throws(CannotCheck) {
        let main = try confirmReady()
        atStart = try lookOnly([])

        desk.say(
            "Test windows will open for about half a minute. Please do not move, open or close windows. "
                + "Ctrl-C stops and closes them.")
        hasOpened = true
        let place = CGRect(origin: main.usable.origin, size: Self.freshSize).offsetBy(dx: 60, dy: 60)
        _ = try open(.normal, at: place)
        skipped[try open(.minimized, at: place)] = .minimized
        var arePlaced = true
        for visible in [-200.0, 20] {
            for kind in [TestWindow.minimized, .hidden] {
                let number = try open(kind, at: try placePastTheEdge(showing: visible))
                skipped[number] = kind
                let window = lostWindow(number, in: try windows())
                if window.map({ isWhollyOutside($0) }) != (visible < 0) { arePlaced = false }
            }
        }
        if !arePlaced {
            results.couldNotRun(
                .skipped, "macOS did not leave every minimized and hidden window past the edge or wholly outside")
        }
        let nothingLost = try rescue([])
        results.expect(nothingLost.real, status: 0, "with nothing lost")

        try checkRescue()
        try checkFrozen(at: place.offsetBy(dx: 60, dy: 60))
        let failures = results.failureCount
        results.expect(try run(["--no-such-option"]), status: 2, "with an unknown option")
        try confirmNothingFailed(since: failures)

        if withFullscreen {
            try checkFullscreen()
        } else {
            results.notes.append("The fullscreen window was left out. Add --fullscreen to include it.")
        }
    }

    // MARK: Before anything moves

    private func confirmReady() throws(CannotCheck) -> Screen {
        try confirmNoOmniWM()
        guard desk.isTrusted else {
            throw CannotCheck(
                reason: "The terminal needs the Accessibility permission. Turn it on in System Settings > "
                    + "Privacy & Security > Accessibility, then run this again.")
        }
        guard !desk.testApplicationIsRunning else {
            throw CannotCheck(reason: "A test application is already running. Close it first.")
        }
        guard let main = desk.screens.first(where: \.isMain), !main.isParking else {
            throw CannotCheck(reason: "The main display was not found, or it is the parking display.")
        }
        try confirmNoneIsLost(try windows())
        return main
    }

    private func confirmNoOmniWM() throws(CannotCheck) {
        if desk.omniWMIsRunning { throw CannotCheck(reason: "OmniWM is running. Quit it first.") }
    }

    private func confirmNoneIsLost(_ windows: [Window]) throws(CannotCheck) {
        let screens = desk.screens
        let lost = windows.filter {
            !$0.isTest && $0.isOnScreen && $0.looksReal && screens.areOutOfReach($0.frame)
        }
        if !lost.isEmpty { throw Self.wouldMove(Set(lost.map(\.application))) }

        // macOS does not always count a window as on screen if it is wholly outside every display, and the
        // application may not report it. Then nothing else would notice it. Closed windows stay in the list too.
        let outside = windows.filter {
            !$0.isTest && !$0.isOnScreen && $0.looksReal && screens.areWhollyBeside($0.frame)
                && desk.isOpen($0)
        }
        guard outside.isEmpty else {
            throw CannotCheck(
                reason: "Not a test window, but outside every display: "
                    + "\(Set(outside.map(\.application)).sorted().joined(separator: ", ")). "
                    + "Bring it back first. If you cannot find it, quit the application and open it again.")
        }
    }

    private static func wouldMove(_ applications: Set<String>) -> CannotCheck {
        CannotCheck(
            reason: "Not a test window, but out of reach: \(applications.sorted().joined(separator: ", ")). "
                + "The rescue would move it. Bring it back first.")
    }

    /// Runs `--dry-run`. It can know about a lost window that the window list does not show. Unless its answer
    /// is right about the test windows in `lost`, it proves nothing about the others, and no rescue may follow.
    private mutating func lookOnly(_ lost: [Int]) throws(CannotCheck) -> Run {
        let failures = results.failureCount
        let look = try run(["--dry-run"])
        let couldNotRunStatus: Int32 = 2
        if look.status == couldNotRunStatus {
            throw CannotCheck(reason: "gather-windows could not run. Run it with --dry-run to see why.")
        }
        let tests = Set(TestAppKind.allCases.map(\.name))
        let others = Set(look.windowsPerApplication.map(\.name)).subtracting(tests)
        if !others.isEmpty { throw Self.wouldMove(try printable(others)) }

        // Only names of test applications are left, and a count is a number, so no title can be printed here.
        let listed = look.windowsPerApplication.map { "\($0.name): \($0.count.map(String.init) ?? "no number")" }
        let expected = lost.isEmpty ? [] : ["\(TestAppKind.windows.name): \(lost.count)"]
        checkCounts(in: look)
        results.judge(
            .dryRun, listed == expected, nil,
            "listed \(listed.isEmpty ? "nothing" : listed.joined(separator: ", ")) and not "
                + (expected.first ?? "nothing"))
        let expectedStatus: Int32 = lost.isEmpty ? 0 : 1
        let when = !hasOpened ? "before any test window was open"
            : lost.isEmpty ? "with nothing lost and --dry-run" : "with a lost window and --dry-run"
        if look.status != expectedStatus { results.expect(look, status: expectedStatus, when) }
        try confirmNothingFailed(since: failures)
        return look
    }

    /// After every run that must only look, whatever it did wrong.
    private func confirmNothingFailed(since failures: Int) throws(CannotCheck) {
        guard results.failureCount == failures else {
            throw CannotCheck(
                reason: "gather-windows did something wrong in a run that must move nothing, so "
                    + (hasOpened ? "it was not allowed to move anything after that." : "no test window was opened."))
        }
    }

    /// Only names that macOS gives are printed, because a faulty command could print a title.
    private func printable(_ names: Set<String>) throws(CannotCheck) -> Set<String> {
        let known = names.intersection(try windows().map(\.application))
        return known.isEmpty ? ["an unknown application"] : known
    }

    /// An application that did not answer can have a lost window, which the next run would move.
    private func confirmAllWereChecked(by run: Run) throws(CannotCheck) {
        if run.output.contains("macOS did not answer") {
            throw CannotCheck(reason: "macOS did not answer gather-windows.")
        }
        let others = run.applicationsWithProblems.subtracting(TestAppKind.allCases.map(\.name))
        if !others.isEmpty {
            throw CannotCheck(
                reason: "gather-windows did not get an answer from, or cannot move a window of: "
                    + "\(try printable(others).sorted().joined(separator: ", ")). "
                    + "Wait for it or quit it, then run this again.")
        }
        if run.output.contains("macOS gave no complete window list") {
            throw CannotCheck(reason: "macOS gave gather-windows no complete window list.")
        }
    }

    private func confirmSameDisplays() throws(CannotCheck) {
        if Self.displays(of: desk) != displays {
            throw CannotCheck(reason: "The displays changed, so the check ended early.")
        }
    }

    // MARK: The cases

    private mutating func checkRescue() throws(CannotCheck) {
        let edge = try open(.normal, at: try placePastTheEdge(showing: 20))
        let outside = try open(.normal, at: try placePastTheEdge(showing: -200))
        let before = try windows()
        guard let atEdge = lostWindow(edge, in: before) else {
            throw CannotCheck(reason: "macOS did not leave the test window past the edge of the display.")
        }
        // Even if a strip of it is in view, it is lost and will be moved.
        let further = lostWindow(outside, in: before)
        let isOutside = further.map { isWhollyOutside($0) } == true
        if !isOutside { results.couldNotRun(.rescue, "macOS did not leave a window wholly outside every display") }

        let pass = try rescue([edge] + (further == nil ? [] : [outside]))
        results.expect(pass.dryRun, status: 1, "with a lost window and --dry-run")
        results.expect(pass.real, status: 0, "after the rescue")
        judgeReturn(of: atEdge, in: pass.after, as: .rescue, "past the edge")
        if let further {
            let listed = further.isOnScreen ? "listed" : "not listed"
            judgeReturn(
                of: further, in: pass.after, as: .rescue,
                isOutside ? "wholly outside, \(listed) by macOS as on screen" : "also past the edge")
        }
        try close([edge, outside])
    }

    private mutating func checkFrozen(at place: CGRect) throws(CannotCheck) {
        let lost = try open(.normal, at: try placePastTheEdge(showing: 20))
        let frozen = try open(.frozen, at: place)
        guard let atEdge = lostWindow(lost, in: try windows()) else {
            throw CannotCheck(reason: "macOS did not leave the test window past the edge of the display.")
        }
        let pass = try rescue([lost])
        if desk.isStillFrozen(frozen) {
            if !isTooSlow(pass.real) {
                results.measured(.frozen, "took \(pass.real.time) of \(settings.text(.checkRescueTime)) at most")
            }
            // An indented line counts moved windows, so it does not say that something is wrong.
            let isNamed = pass.real.output.split(separator: "\n").contains {
                $0.contains(TestAppKind.frozen.name) && !$0.hasPrefix(" ")
            }
            results.judge(.frozen, isNamed, "named the frozen application", "did not name the frozen application")
            judgeReturn(of: atEdge, in: pass.after, as: .frozen, "the other window")
            results.expect(pass.real, status: 1, "with a frozen application")
        } else {
            results.couldNotRun(.frozen, "the test application did not stay frozen")
        }
        try close([lost, frozen])
    }

    private mutating func checkFullscreen() throws(CannotCheck) {
        try close(try windows().filter(\.isTest).map(\.number))
        skipped = [:]
        atStart = try lookOnly([])
        let pointer = desk.pointer
        // The rescue goes to the main display, and the terminal is usually where the pointer is.
        let screen = desk.screens.filter { !$0.isParking }.min {
            ($0.isMain ? 2 : 0) + ($0.frame.contains(pointer) ? 1 : 0)
                < ($1.isMain ? 2 : 0) + ($1.frame.contains(pointer) ? 1 : 0)
        }
        guard let screen else { throw CannotCheck(reason: "No visible display was found.") }
        let place = CGRect(origin: screen.usable.origin, size: Self.freshSize).offsetBy(dx: 60, dy: 60)
        skipped[try open(.fullscreen, at: place)] = .fullscreen
        _ = try rescue([])
        desk.closeAll()
        // The display goes back to its ordinary Space.
        desk.wait(settings.time(.checkFullscreenCloses))
    }

    // MARK: Running and judging

    /// Looks first, then lets `gather-windows` move the lost windows.
    private mutating func rescue(_ lost: [Int]) throws(CannotCheck) -> Pass {
        let dryRun = try lookOnly(lost)
        let real = try run([], mayMove: lost)
        checkCounts(in: real)
        return Pass(dryRun: dryRun, real: real, after: try windows())
    }

    private mutating func run(_ arguments: [String], mayMove: [Int] = []) throws(CannotCheck) -> Run {
        try confirmNoOmniWM()
        let before = try windows()
        try confirmSameDisplays()
        try confirmNoneIsLost(before)
        let outOfView = try ordinaryWindowsOutOfView(in: before)
        // The same for every run. No case may take longer.
        let run = desk.gatherWindows(arguments, limit: settings.time(.checkRescueTime))
        // A window can still be on its way.
        desk.wait(settings.time(.checkPauseAfterRescue))
        let after = try windows()
        try confirmSameDisplays()
        runs += 1

        let isPrivate = !run.output.contains(title) && !run.output.contains("safe to close")
        results.judge(.titles, isPrivate, nil, "a title was printed by run \(runs)")
        results.replace(.titles, "no title in the output of \(runs) runs")
        let mayGoOn = judgeMoves(
            Comparison(before: before, after: after), gone: outOfView.filter { !isThere($0, in: after) },
            isDryRun: arguments == ["--dry-run"], mayMove: mayMove)
        judgeSkipped(before: before, after: after)

        guard run.ended else {
            results.failed(.frozen, "did not finish within \(settings.text(.checkRescueTime)), and was stopped")
            throw CannotCheck(reason: "gather-windows did not finish, so the check ended early.")
        }
        if isTooSlow(run) {
            results.failed(.frozen, "took \(run.time), more than \(settings.text(.checkRescueTime))")
        }
        guard mayGoOn else {
            throw CannotCheck(reason: "A window changed that must stay as it is, so the check ended early.")
        }
        guard run.outputIsComplete else {
            throw CannotCheck(reason: "The output of gather-windows did not arrive completely, so the check ended early.")
        }
        try confirmAllWereChecked(by: run)
        return run
    }

    /// Windows of the owner that are minimized, in a hidden application or on another Space. macOS also lists
    /// tabs, helper windows and closed windows there, which can disappear by themselves.
    private func ordinaryWindowsOutOfView(in windows: [Window]) throws(CannotCheck) -> [Window] {
        var reported: [Int32: Set<Int>] = [:]
        var ordinary: [Window] = []
        for window in windows where !window.isTest && !window.isOnScreen && window.looksReal {
            if !desk.isOpen(window) {
                guard let answer = reported[window.pid] ?? desk.reportedWindows(of: window.pid) else {
                    throw CannotCheck(
                        reason: "\(window.application) did not say which windows it has. "
                            + "Wait for it or quit it, then run this again.")
                }
                reported[window.pid] = answer
                guard answer.contains(window.number) else { continue }
            }
            ordinary.append(window)
        }
        return ordinary
    }

    /// macOS can still list a window that was closed. Without an answer, a listed window counts as there.
    private func isThere(_ window: Window, in windows: [Window]) -> Bool {
        guard let now = windows.first(where: { $0.number == window.number && $0.pid == window.pid }) else { return false }
        return now.isOnScreen || desk.isOpen(now)
            || desk.reportedWindows(of: now.pid)?.contains(now.number) != false
    }

    private func isTooSlow(_ run: Run) -> Bool { run.seconds > settings.time(.checkRescueTime).inSeconds }

    /// False if the command changed a window of the owner, or anything during a dry run. It must not run again.
    private mutating func judgeMoves(
        _ comparison: Comparison, gone: [Window], isDryRun: Bool, mayMove: [Int]
    ) -> Bool {
        let criterion = isDryRun ? Criterion.dryRun : .nothingElse
        // After a rescue, the skipped ones are judged on their own.
        let ignored = isDryRun ? [] : Set(mayMove).union(skipped.keys)
        var changes = comparison.moved.map { (window: $0.before, text: "moved\($0.line.dropFirst())") }
        changes += (comparison.closed + comparison.leftView).map {
            ($0, "a window of \($0.application) is no longer in view")
        }
        changes += gone.map { ($0, "a window of \($0.application) that was not in view is gone") }
        changes += (comparison.opened + comparison.cameIntoView).map {
            ($0, "a window of \($0.application) came into view")
        }
        changes.removeAll { ignored.contains($0.window.number) }
        for change in changes { results.failed(criterion, change.text) }
        results.measuredRun(criterion)
        return !changes.contains { isDryRun || !$0.window.isTest }
    }

    private mutating func judgeSkipped(before: [Window], after: [Window]) {
        for (number, kind) in skipped {
            let old = before.first { $0.number == number }
            let new = after.first { $0.number == number }
            if old == nil || new?.frame != old?.frame || new?.isOnScreen != old?.isOnScreen {
                results.failed(.skipped, "the \(kind.rawValue) window changed")
            }
        }
    }

    private mutating func checkCounts(in run: Run) {
        for (kind, windows) in Dictionary(grouping: skipped.values, by: \.self)
            .sorted(by: { $0.key.rawValue > $1.key.rawValue })
        {
            let word = kind == .hidden ? "in hidden applications" : kind.rawValue
            guard let old = atStart?.count(before: word), let new = run.count(before: word) else {
                results.failed(.skipped, "\(kind.rawValue) windows were not counted")
                continue
            }
            results.judge(
                .skipped, new == old + windows.count, "\(kind.rawValue) left alone and counted (\(old) to \(new))",
                "\(kind.rawValue) count went from \(old) to \(new), not \(old + windows.count)")
        }
    }

    private mutating func judgeReturn(of lost: Window, in after: [Window], as criterion: Criterion, _ what: String) {
        guard let window = after.first(where: { $0.number == lost.number }), window.isOnScreen else {
            return results.failed(criterion, "\(what): the window is not in view")
        }
        let isBack = desk.screens.contains { $0.isMain && $0.usable.contains(window.frame) }
            && window.frame.hasSameSize(as: lost.frame)
        let text = "\(what): \(lost.frame.text) to \(window.frame.text)"
        results.judge(criterion, isBack, text, text)
    }

    // MARK: Windows

    private func windows() throws(CannotCheck) -> [Window] {
        guard let windows = desk.windows() else { throw CannotCheck(reason: "macOS gave no window list.") }
        return windows
    }

    private func open(_ kind: TestWindow, at frame: CGRect) throws(CannotCheck) -> Int {
        guard let number = desk.open(kind, at: frame, title: title) else {
            throw CannotCheck(reason: "The \(kind.rawValue) test window did not open.")
        }
        return number
    }

    /// Waits until macOS no longer lists them, or they would seem to disappear during the next run.
    private func close(_ numbers: [Int]) throws(CannotCheck) {
        desk.close(numbers)
        let pause = settings.time(.checkPauseBetweenWindowLists)
        var waited = Duration.zero
        while try windows().contains(where: { numbers.contains($0.number) }) {
            guard waited < settings.time(.checkWindowCloses) else {
                throw CannotCheck(reason: "macOS still lists a test window that was closed.")
            }
            desk.wait(pause)
            waited += pause
        }
    }

    private func lostWindow(_ number: Int, in windows: [Window]) -> Window? {
        let screens = desk.screens
        return windows.first { $0.number == number && screens.areOutOfReach($0.frame) }
    }

    private func isWhollyOutside(_ window: Window) -> Bool { desk.screens.areWhollyBeside(window.frame) }

    /// Past the right edge of the display furthest to the right, where no other display can show it.
    private func placePastTheEdge(showing visible: CGFloat) throws(CannotCheck) -> CGRect {
        guard let last = desk.screens.max(by: { $0.frame.maxX < $1.frame.maxX }) else {
            throw CannotCheck(reason: "No display was found.")
        }
        return CGRect(
            origin: CGPoint(x: (last.frame.maxX - visible).rounded(), y: (last.usable.minY + 200).rounded()),
            size: Self.freshSize)
    }
}

extension Run {
    var time: String {
        let tenths = Int((seconds * 10).rounded(.up))
        return "\(tenths / 10).\(tenths % 10) s"
    }

    /// The lines such as "  Mail: 2".
    var windowsPerApplication: [(name: String, count: Int?)] {
        output.split(separator: "\n").filter { $0.hasPrefix("  ") }.map { line in
            let colon = line.lastIndex(of: ":") ?? line.endIndex
            let count = Int(line[colon...].dropFirst(2)).flatMap { line[colon...] == ": \($0)" ? $0 : nil }
            return (String(line[..<colon].dropFirst(2)), count)
        }
    }

    /// The names in lines such as "Mail did not answer, so its windows could not be checked."
    var applicationsWithProblems: Set<String> {
        let problems = [" did not answer", " does not report ", " has "]
        return Set(
            output.split(separator: "\n").filter { !$0.hasPrefix(" ") }.compactMap { line in
                problems.compactMap { line.firstRange(of: $0)?.lowerBound }.min().map { String(line[..<$0]) }
            })
    }

    /// The number before a word in the output, such as 3 in "3 minimized".
    func count(before word: String) -> Int? {
        guard let line = output.split(separator: "\n").first(where: { $0.hasPrefix("Skipped:") }),
            let found = line.firstRange(of: " \(word)")
        else { return nil }
        return Int(line[..<found.lowerBound].reversed().prefix(while: \.isNumber).reversed().map(String.init).joined())
    }
}
