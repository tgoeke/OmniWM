import CoreGraphics
import Foundation
import OmniparkCore
import OmniparkSettings
import Testing

@testable import CheckCore

/// The numbers are those of the acceptance criteria in story S1.09.
@MainActor @Suite struct ManyCheckTests {
    private let marker = "marker12345"

    private func check(_ desk: FakeCrowd, _ arguments: [String] = []) throws -> CheckReport {
        ManyCheck.run(on: desk, options: try ManyOptions(arguments), marker: marker, settings: desk.settings)
    }

    private func numbers(_ word: String, in report: CheckReport) -> Set<Int> {
        Set(report.lines.filter { $0.hasPrefix(word) }.compactMap {
            Int($0.dropFirst(word.count).drop { $0 == " " }.prefix { $0 != "." })
        })
    }

    @Test func workingToolsPassEveryCheck() throws {
        let desk = FakeCrowd()
        let report = try check(desk)
        #expect(numbers("passed", in: report) == [1, 2, 3, 5, 6, 8], "\(report.lines)")
        #expect(report.status == 0)
        #expect(report.lines[0].contains("200 windows of 4 applications, on the displays: 100, 100"))
        #expect(report.lines[1].contains("200 of 200 back, run 1 took 3.3 s"))
        // 201 windows, 0.1 seconds each, and one second since the look before the first one.
        #expect(report.lines[2].contains("201 windows, 200 of them test windows, hidden in 21.0 s"), "\(report.lines[2])")
        #expect(report.lines[2].contains("and returned in 10."), "\(report.lines[2])")
        #expect(report.lines[4].contains("before 800 MB, with the windows open 900 MB, while they were hidden 1000 MB"))
        #expect(report.lines.contains { $0.contains("moved by 1920 across") })
        #expect(!report.lines.contains { $0.contains("Notes from Main") })
        #expect(desk.steps == ["gather --dry-run", "open", "move", "move", "gather ", "move", "parktest apps --all --put-back", "close"])
        #expect(desk.tests.isEmpty)
    }

    // MARK: Options

    @Test func readsTheOptions() throws {
        #expect(try ManyOptions([]).windows == 200 && !ManyOptions([]).keepOpen)
        let options = try ManyOptions(["--keep-open", "--windows", "4"])
        #expect(options.windows == 4 && options.keepOpen)
    }

    @Test(arguments: [
        ["--windows"], ["--windows", "3"], ["--windows", "201"], ["--windows", "x"], ["--windows", "4", "--windows", "5"],
        ["--keep-open", "--keep-open"], ["--all"],
    ])
    func refusesBadOptions(_ arguments: [String]) {
        #expect(throws: ManyOptions.Bad.self) { try ManyOptions(arguments) }
    }

    // MARK: 1

    @Test(arguments: [(4, [1, 1, 1, 1]), (50, [13, 13, 12, 12]), (200, [50, 50, 50, 50])])
    func c1_fourApplicationsShareTheWindows(count: Int, expected: [Int]) throws {
        let desk = FakeCrowd()
        #expect(try check(desk, ["--windows", "\(count)"]).status == 0)
        #expect(desk.counts == expected)
        for screen in desk.screens {
            #expect(desk.places.count { screen.usable.contains($0) } == count / 2)
        }
        #expect(Set(desk.places.map(\.text)).count == count)
    }

    @Test func c1_everyPlaceIsWhollyOnItsDisplay() {
        let displays = [
            CGRect(x: 0, y: 30, width: 3360, height: 1860), CGRect(x: -2160, y: -900.5, width: 2160, height: 3840),
            CGRect(x: 3360, y: 0, width: 1692, height: 3008), CGRect(x: 0, y: 1890, width: 1024, height: 744),
        ]
        for display in displays {
            for index in 0..<200 {
                let frame = CGRect(origin: ManyCheck.place(index, on: display), size: CGSize(width: 300, height: 200))
                #expect(display.contains(frame), "\(index) on \(display)")
            }
        }
    }

    @Test(arguments: [1, 3]) func c1_saysWhichWindowsAreMissingAndEnds(missing: Int) throws {
        let desk = FakeCrowd()
        desk.missing = missing
        let report = try check(desk)
        #expect(report.status == 2)
        #expect(report.lines[0].contains("macOS lists \(200 - missing) of 200 test windows"), "\(report.lines)")
        #expect(desk.tests.isEmpty)
        #expect(desk.steps == ["gather --dry-run", "open", "close"])
        #expect(numbers("passed", in: report) == [5])
    }

    // MARK: 2

    @Test func c2_runsAgainIfTheTimeWasNotEnough() throws {
        let desk = FakeCrowd()
        desk.movesPerRun = 90
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[1].contains("run 1 took 8.0 s and left 110, run 2 took 8.0 s and left 20, run 3 took 3.3 s"))
    }

    @Test func c2_runsAtMostFiveTimes() throws {
        let desk = FakeCrowd()
        desk.fault = .neverFinishesTheRescue
        let report = try check(desk)
        #expect(desk.steps.count { $0 == "gather " } == 5)
        #expect(report.status == 1)
        #expect(report.lines[1].contains("195 of 200 windows were still out of reach"), "\(report.lines)")
        // The times are there although it failed.
        #expect(report.lines.contains { $0.hasPrefix("gather-windows: 5 of 200 back, run 1 took 8.0 s") })
    }

    @Test func c2_endsIfTheWindowsAreNotOutOfReach() throws {
        let desk = FakeCrowd()
        desk.macOSPullsBack = true
        let report = try check(desk)
        #expect(report.status == 2 && !desk.steps.contains("gather "))
        #expect(report.lines.contains { $0.contains("did not leave 200 test windows out of reach") }, "\(report.lines)")
    }

    @Test func c2_nothingMoreRunsOnceAWindowOfTheOwnerMoved() throws {
        let desk = FakeCrowd()
        desk.fault = .movesTheOwnersWindow
        desk.movesPerRun = 90
        #expect(try check(desk).lines.contains { $0.contains("Notes: 100,100 800 x 600 to 103,100 800 x 600") })
        #expect(desk.steps.count { $0 == "gather " } == 1)
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") })
    }

    /// It then gives no number for them.
    @Test func c2_aTestApplicationThatDidNotAnswerMeansAnotherRun() throws {
        let desk = FakeCrowd()
        desk.silentAtFirst = [100, 102]
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[1].contains("run 1 took 3.3 s and left 100, run 2 took"))
        #expect(report.lines.contains { $0.hasPrefix("Run 1: gather-windows did not say how many it left") })

        // The number that it gives for the others must still be right.
        for (fault, status) in [(nil, 0), (CrowdFault.namesTooFew, 1)] {
            let desk = FakeCrowd()
            desk.silentAtFirst = [100]
            desk.movesPerRun = 120
            desk.fault = fault
            #expect(try check(desk).status == status)
        }
    }

    @Test(arguments: [
        ("Omnipark Test Windows did not answer, so its windows could not be checked.", "a test application that did not answer"),
        ("macOS gave no complete window list, so some windows", "an incomplete window list from macOS"),
        ("The displays changed during this run, or macOS did not answer. Run this again", "because of displays that changed"),
        ("Notes did not answer, so its windows could not be checked.", "a problem with Notes"),
    ])
    func c2_acceptsAKnownReasonOnceEveryWindowIsBack(warning: String, reason: String) throws {
        let desk = FakeCrowd()
        desk.warning = warning
        let report = try check(desk)
        #expect(report.status == 0 && desk.steps.count { $0 == "gather " } == 1, "\(report.lines)")
        #expect(report.lines.contains { $0.hasPrefix("Run 1: every window was back") && $0.contains(reason) }, "\(report.lines)")
    }

    @Test(arguments: [CrowdFault.saysOneWithEveryWindowBack, .resizes, .movesTheOwnersWindow, .rescueNeverEnds])
    func c2_showsWhatGatherWindowsSaidIfSomethingWasWrong(fault: CrowdFault) throws {
        let desk = FakeCrowd()
        desk.fault = fault
        #expect(try check(desk).lines.contains { $0.hasPrefix("gather-windows said in run 1:") })
    }

    @Test func c2_showsTheOutputOfEveryRunThatEndedWithOne() throws {
        let desk = FakeCrowd()
        desk.movesPerRun = 90
        let lines = try check(desk).lines
        let said = lines.filter { $0.hasPrefix("gather-windows said in run ") }
        #expect(said.count == 2 && said.allSatisfy { $0.contains("\n    Omnipark Test Windows: 90\n") }, "\(lines)")
        #expect(try !check(FakeCrowd()).lines.contains { $0.hasPrefix("gather-windows said") })
    }

    @Test func c8_anOutputWithATitleIsNotShown() throws {
        let desk = FakeCrowd()
        desk.fault = .rescuePrintsATitle
        desk.warning = "macOS gave no complete window list"
        #expect(try !check(desk).lines.contains { $0.hasPrefix("gather-windows said") || $0.contains(marker) })
    }

    /// With the real words of `gather-windows`.
    @Test func c2_countsWhatGatherWindowsSaysIsLeft() {
        let name = "Omnipark Test Windows"
        let output = """
            Moved 90 windows to the main display:
              \(name): 90
            Moved 2 windows to the main display, but not wholly into view, or with the wrong size:
              \(name): 2
            Could not move 4 windows:
              Mail: 1
              \(name): 3
            Could not finish with 60 windows in time. They may have moved, or may still move:
              \(name): 60
            \(name) has 5 windows that went out of reach during this run. Run this again.
            Skipped: 7 minimized, 0 fullscreen, 0 in hidden applications.
            """
        #expect(Run(output: output, status: 1, seconds: 8).unfinishedTestWindows == 70)
        #expect(Run(output: "\(name) did not answer, so its", status: 1, seconds: 8).unfinishedTestWindows == 0)
    }

    // MARK: Faults

    nonisolated static let faults: [(CrowdFault, Set<Int>)] = [
        (.losesAWindow, [2]), (.saysZeroWithWindowsLeft, [2]), (.namesTooFew, [2]),
        (.neverFinishesTheRescue, [2]), (.resizes, [2]), (.movesTheOwnersWindow, [2, 5]), (.rescueNeverEnds, [2]),
        (.saysOneWithEveryWindowBack, [2]), (.rescuePrintsATitle, [8]),
        (.leavesATestWindowOut, [3]), (.hidesOneLess, [3]), (.leavesAPieceInView, [3]), (.showsAWindowForAMoment, [3]),
        (.hidesTooShortly, [3]), (.doesNotReturnATestWindow, [3]), (.returnsTwoPointsOff, [3]), (.returnsAnotherSize, [3]),
        (.doesNotReturnTheOwnersWindow, [3, 5]), (.parktestCrashes, [3, 5]), (.parktestNeverEnds, [3, 5]),
        (.parktestIsSlow, [3]), (.parktestPrintsATitle, [8]),
        (.leavesTheParkingDisplay, [5]), (.leavesADisplayMoved, [5]), (.movesTheTerminal, [5]), (.leavesATestApplication, [5]),
    ]

    @Test(arguments: faults) func theRightCheckFails(fault: CrowdFault, expected: Set<Int>) throws {
        let desk = FakeCrowd()
        desk.fault = fault
        let report = try check(desk)
        #expect(numbers("FAILED", in: report) == expected, "\(report.lines)")
        #expect(report.status == 1)
        #expect(!(report.lines + desk.said).contains { $0.contains(marker) })
        #expect(desk.tests.isEmpty)
    }

    @Test func everyFaultIsTried() {
        #expect(Set(Self.faults.map(\.0)) == Set(CrowdFault.allCases))
    }

    // MARK: 3

    @Test func c3_namesEveryWindowThatDidNotReturn() throws {
        let desk = FakeCrowd()
        desk.fault = .returnsTwoPointsOff
        let report = try check(desk)
        #expect(report.lines.contains { $0.contains("  Omnipark Test Windows: 30,60 300 x 200 to 30,62 300 x 200") }, "\(report.lines)")
        #expect(report.lines.contains { $0.contains("1 window did not return") })
    }

    @Test func c3_showsWhyParktestDidNotStart() throws {
        let desk = FakeCrowd()
        desk.before = { desk, step in
            if step.hasPrefix("parktest") { desk.refusal = "Slack did not answer.\nNo window was moved and no display was created." }
        }
        let report = try check(desk)
        #expect(report.status == 2)
        #expect(report.lines.contains("  Slack did not answer."), "\(report.lines)")
        #expect(numbers("passed", in: report) == [5])
        #expect(numbers("not run", in: report) == [1, 2, 3, 6, 8])
    }

    @Test func c3_parktestGetsTheTimeThatTheWindowsStayHiddenOnTop() throws {
        let desk = FakeCrowd(try Settings(json: Data(#"{ "parking.timeHidden": 30, "check.parktestTime": 100 }"#.utf8)))
        let report = try check(desk)
        #expect(desk.parktestLimit == .seconds(130))
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines.suffix(3) == [
            "Changed settings:", "  parking.timeHidden: 30 s, default 20 s", "  check.parktestTime: 100 s, default 600 s",
        ])
    }

    /// `parktest` hides small ordinary windows too, and counts them.
    @Test func c3_countsSmallWindowsToo() throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
                frame: CGRect(x: 100, y: 800, width: 90, height: 40)))
        let report = try check(desk)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[2].contains("202 windows, 200 of them test windows"))
    }

    @Test func c3_aSmallHelperThatClosesDoesNotSpoilTheTimes() throws {
        let desk = FakeCrowd()
        desk.list?.append(
            Window(
                number: 9, pid: 2, application: "Terminal", isTest: false, isOnScreen: true,
                frame: CGRect(x: 100, y: 800, width: 90, height: 40)))
        desk.before = { desk, step in if step == "parktest" { desk.list?.removeAll { $0.number == 9 } } }
        let report = try check(desk)
        #expect(report.status == 0 && report.lines[2].contains("returned in 10.1 s"), "\(report.lines)")
    }

    @Test func c3_isNotEndedByForce() throws {
        let desk = FakeCrowd()
        desk.fault = .parktestNeverEnds
        #expect(try check(desk).lines.contains { $0.contains("still running, and was not ended by force") })
    }

    // MARK: 4

    @Test func c4_keepsTheWindowsOpenUntilCtrlC() throws {
        let desk = FakeCrowd()
        var waits = 0
        desk.before = { desk, step in
            guard step == "wait", desk.said.last?.contains("stay open for the crash test") == true else { return }
            waits += 1
            // The crash test: macOS moves the windows, and then parktest restore returns all but one.
            if waits == 10 { desk.change(100) { $0.frame.origin.x += 900 } }
            if waits == 1000 { desk.pressCtrlC() }
        }
        let report = try check(desk, ["--keep-open"])
        #expect(waits >= 1000)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines.contains("Before they closed, 199 of 200 test windows were in their places."))
        let said = try #require(desk.said.last)
        #expect(said.contains("passed  3.") && said.contains("Ctrl-C") && !said.contains(" 5. "))
    }

    @Test func c4_endsIfTheTestApplicationsCloseThemselves() throws {
        let desk = FakeCrowd()
        desk.before = { desk, step in
            if step == "wait", desk.said.last?.contains("stay open for the crash test") == true { desk.closeAll() }
        }
        let report = try check(desk, ["--keep-open"])
        #expect(report.status == 0 && report.lines.contains("The test windows were closed before Ctrl-C."), "\(report.lines)")
    }

    // MARK: 5

    /// Before each step, and during every wait.
    @Test(arguments: ["open", "move", "gather ", "wait"], 1...3)
    func c5_ctrlCEndsTheCheckAtEveryStep(step: String, time: Int) throws {
        let desk = FakeCrowd()
        var count = 0
        desk.before = { desk, now in
            if now == step { count += 1 }
            if now == step, count == time { desk.pressCtrlC() }
        }
        let report = try check(desk)
        guard count >= time else { return }
        #expect(desk.tests.isEmpty)
        #expect(report.status == 2, "\(report.lines)")
        #expect(report.lines.contains("The check was stopped early."), "\(report.lines)")
        #expect(numbers("passed", in: report) == [5])
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") } || step == "wait")
    }

    @Test(arguments: [0, 50, 250, 420]) func c5_ctrlCWhileWindowsAreHiddenReturnsThemFirst(look: Int) throws {
        let desk = FakeCrowd()
        var looks = 0
        desk.before = { desk, step in
            guard step == "parktest" else { return }
            looks += 1
            if looks > look { desk.isStopping = true }
        }
        let report = try check(desk)
        #expect(report.status == 2, "\(report.lines)")
        #expect(numbers("passed", in: report) == [5])
        #expect(desk.list?.first?.frame.origin == CGPoint(x: 100, y: 100))
    }

    @Test func c5_nothingMoreRunsOnceTheDisplaysChanged() throws {
        let desk = FakeCrowd()
        desk.before = { desk, step in if step == "gather " { desk.screens.removeLast() } }
        let report = try check(desk)
        #expect(report.lines.contains { $0.contains("The displays changed") })
        #expect(!desk.steps.contains { $0.hasPrefix("parktest") })
        #expect(numbers("FAILED", in: report) == [5])
    }

    @Test func c5_opensNothingIfItCannotRun() throws {
        let long = try Settings(json: Data(#"{ "parking.timeHidden": 3600 }"#.utf8))
        let reasons: [(String, Settings, (FakeCrowd) -> Void)] = [
            ("OmniWM is running", Settings(), { $0.omniWMIsRunning = true }),
            ("Accessibility", Settings(), { $0.isTrusted = false }),
            ("already running", Settings(), { $0.alreadyRuns = true }),
            ("no window list", Settings(), { $0.list = nil }),
            ("out of reach: Notes.", Settings(), { $0.change(1) { $0.frame.origin.x = 4450 } }),
            ("Run parktest restore first", Settings(), { $0.parktestHasSavedPositions = true }),
            ("out of reach: Mail.", Settings(), { $0.refusal = "Would move 1 window to the main display:\n  Mail: 1" }),
            ("an answer from, or cannot move a window of: Mail", Settings(), { $0.refusal = "Mail did not answer, so" }),
            ("close themselves after 4200 s", long, { _ in }),
        ]
        for (reason, settings, prepare) in reasons {
            let desk = FakeCrowd(settings)
            prepare(desk)
            let report = try check(desk)
            #expect(report.lines.first?.contains(reason) == true, "\(reason): \(report.lines)")
            #expect(report.status == 2 && desk.opened == 0 && desk.said.isEmpty)
            #expect(report.lines.contains("No test window was opened and nothing was moved."))
        }
    }

    @Test func c5_aTestApplicationThatDoesNotAnswerEndsTheCheck() throws {
        let desk = FakeCrowd()
        desk.doesNotMove = true
        #expect(try check(desk).status == 2)
        #expect(desk.tests.isEmpty)
    }

    // MARK: 6

    @Test(arguments: 0..<3) func c6_isNotRunIfAnyMemoryIsUnknown(missing: Int) throws {
        let desk = FakeCrowd()
        desk.memory[missing] = nil
        let report = try check(desk)
        #expect(report.status == 2)
        #expect(numbers("not run", in: report) == [6] && numbers("FAILED", in: report) == [], "\(report.lines)")
        #expect(report.lines[4].contains("not measured") && report.lines[4].contains("00 MB"))
    }

    // MARK: 7

    /// A good run on the desk has other lines too.
    @Test func c7_theREADMESaysWhichLinesMustPass() throws {
        let lines = try check(FakeCrowd()).lines
        #expect(lines.contains("parktest said:") && lines.contains("0 failed, 0 not run"))
        #expect(lines.contains { $0.contains("moved by 1920") && $0.contains("put back") })
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let readme = try String(contentsOf: project.appending(path: "README.md"), encoding: .utf8)
        for text in ["every numbered line begins with `passed`", "`0 failed, 0 not run`", "`parktest said:` that the U32J59x moved by 1920"] {
            #expect(readme.contains(text), "\(text)")
        }
    }
}
