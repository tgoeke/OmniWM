import CoreGraphics
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Testing

@testable import CheckCore

/// The numbers are those of the acceptance criteria in story S1.03.
@MainActor @Suite struct RescueCheckTests {
    private let marker = "marker12345"

    private func check(_ desk: FakeDesk, fullscreen: Bool = false, settings: Settings = Settings()) -> CheckReport {
        RescueCheck.run(on: desk, withFullscreen: fullscreen, marker: marker, settings: settings)
    }

    private func numbers(_ word: String, in report: CheckReport) -> Set<Int> {
        Set(report.lines.filter { $0.hasPrefix(word) }.compactMap {
            Int($0.dropFirst(word.count).drop { $0 == " " }.prefix { $0 != "." })
        })
    }

    @Test func aWorkingCommandPassesEveryCheck() {
        let desk = FakeDesk()
        let report = check(desk)
        #expect(numbers("passed", in: report) == Set(1...7), "\(report.lines)")
        #expect(report.status == 0)
        #expect(report.lines[0].contains("past the edge: 4480,130 420 x 300 to 0,30 420 x 300"))
        #expect(report.lines[0].contains("wholly outside, not listed by macOS as on screen: 4700,130"))
        #expect(report.lines[3].contains("took 1.3 s of 10 s at most"))
        #expect(report.lines[5].contains("minimized left alone and counted (2 to 5)"))
        #expect(report.lines.contains { $0.contains("--fullscreen") })
        #expect(desk.said.count == 1)
        #expect(desk.said.first?.contains("do not move, open or close windows") == true)
        #expect(desk.kinds.isEmpty)
        desk.wait(.seconds(1))
        #expect(desk.list?.count == 2)
    }

    @Test func c6_fullscreenIsIncludedOnRequest() {
        let desk = FakeDesk()
        let report = check(desk, fullscreen: true)
        #expect(report.status == 0, "\(report.lines)")
        #expect(report.lines[5].contains("fullscreen left alone and counted (0 to 1)"))
        #expect(desk.kinds.isEmpty)
    }

    /// Criterion 9. Each fault, and the checks that must notice it.
    nonisolated static let faults: [(Fault, Set<Int>)] = [
        (.movesNothing, [1, 4]),
        (.resizes, [1, 4]),
        (.resizesByAPoint, [1, 4]),
        (.movesUnderTheMenuBar, [1, 4]),
        (.movesToTheWrongDisplay, [1, 4]),
        (.leavesItOutOfView, [1, 4]),
        (.movesATestWindowInReach, [2]),
        (.closesTheOwnersWindow, [2]),
        (.hidesTheOwnersWindow, [2]),
        (.movesTheOwnersWindow, [2]),
        (.closesATestWindow, [2]),
        (.dryRunMovesTheLostWindow, [3]),
        (.dryRunMovesAnother, [3]),
        (.dryRunHidesTheOwnersWindow, [3]),
        (.dryRunShowsTheOwnersWindow, [3]),
        (.opensTheOwnersWindowAgain, [2]),
        (.dryRunOpensTheOwnersWindowAgain, [3]),
        (.dryRunUnminimizes, [3, 6]),
        (.dryRunListsAnotherNumberWithoutASpace, [3]),
        (.dryRunListsNothing, [3]),
        (.dryRunCountsWrongly, [3]),
        (.dryRunListsNoNumber, [3, 7]),
        (.takesTooLong, [4]),
        (.neverEnds, [4]),
        (.neverEndsWithAFrozenApplication, [4]),
        (.hidesTheFrozenApplication, [4]),
        (.alwaysSaysZero, [5]),
        (.saysOneWithNothingLost, [5]),
        (.acceptsAnything, [5]),
        (.dryRunSaysZeroWithALostWindow, [5]),
        (.saysZeroWithAFrozenApplication, [5]),
        (.realRunSaysOneWithNothingLost, [5]),
        (.saysOneAfterARescue, [5]),
        (.unminimizes, [6]),
        (.movesTheHiddenWindow, [6]),
        (.doesNotCount, [6]),
        (.countsWrongly, [6]),
        (.mixesUpTheCounts, [6]),
        (.rescuesAMinimizedWindow, [6]),
        (.rescuesAHiddenWindow, [6]),
        (.rescuesSkippedWindowsThatAreOutside, [6]),
        (.countsNothingWhenItRescues, [6]),
        (.dryRunCountsNothingWithALostWindow, [6]),
        (.closesAWindowThatIsNotInView, [2]),
        (.dryRunClosesAWindowThatIsNotInView, [3]),
        (.printsATitle, [7]),
        (.printsTheTitleOfTheFrozenApplication, [7]),
        (.printsATitleAsAnApplication, [7]),
        (.printsATitleForABadOption, [7]),
    ]

    @Test(arguments: faults) func c9_theRightCheckFails(fault: Fault, expected: Set<Int>) {
        let desk = FakeDesk()
        desk.fault = fault
        let report = check(desk)
        #expect(numbers("FAILED", in: report) == expected, "\(report.lines)")
        #expect(report.status == 1)
        #expect(!report.lines.contains { $0.contains(marker) })
        #expect(desk.kinds.isEmpty)
    }

    @Test func c9_everyFaultIsTried() {
        #expect(Set(Self.faults.map(\.0)) == Set(Fault.allCases))
    }

    // MARK: Criterion 8

    @Test func c8_stopsBeforeOpeningAnything() {
        let reasons: [(String, (FakeDesk) -> Void)] = [
            ("OmniWM is running", { $0.windowManagers = [.omniWM] }),
            ("OmniSpaceWM is running. Quit it first.", { $0.windowManagers = [.omniSpaceWM] }),
            ("OmniSpaceWM and OmniWM are running. Quit them first.", { $0.windowManagers = WindowManager.allCases }),
            ("needs permission to control other applications", { $0.isTrusted = false }),
            ("already running", { $0.testApplicationIsRunning = true }),
            ("no window list", { $0.list = nil }),
            ("main display", { $0.screens = [] }),
            ("out of reach: Notes.", { $0.change(1) { $0.frame.origin.x = 4450 } }),
        ]
        for (reason, prepare) in reasons {
            let desk = FakeDesk()
            prepare(desk)
            let report = check(desk)
            #expect(report.lines.first?.contains(reason) == true, "\(report.lines)")
            #expect(report.lines.count == 2)
            #expect(report.status == 2)
            #expect(desk.everOpened == 0)
            #expect(desk.said.isEmpty)
            #expect(desk.runs.isEmpty)
        }
    }

    @Test func c8_believesTheDryRunAboutAWindowThatMacOSDoesNotList() {
        let desk = FakeDesk()
        desk.alsoWouldMove = "Mail"
        let report = check(desk)
        #expect(report.lines.first?.contains("out of reach: Mail.") == true)
        #expect(report.status == 2)
        #expect(desk.everOpened == 0)
        #expect(desk.runs == [["--dry-run"]])
    }

    /// macOS can list a window that is wholly outside every display as not on screen, and the application
    /// may not report it to gather-windows either.
    @Test func c8_noticesAWindowOutsideEveryDisplay() {
        let outside = CGRect(x: 9000, y: 100, width: 800, height: 600)
        let desk = FakeDesk()
        desk.change(2) { $0.frame = outside }
        let report = check(desk)
        #expect(report.lines.first?.contains("outside every display: Mail.") == true, "\(report.lines)")
        #expect(report.status == 2 && desk.everOpened == 0 && desk.runs.isEmpty)

        // The same later: no rescue follows.
        let later = FakeDesk()
        later.afterOpening = { $0.change(2) { $0.frame = outside } }
        #expect(check(later).status == 2)
        #expect(!later.runs.contains([]))
    }

    @Test func c8_isNotStoppedByOtherWindowsThatAreNotOnScreen() {
        let changes: [(FakeDesk) -> Void] = [
            // On another Space, also if only a part of it is within a display.
            { $0.change(2) { $0.frame.origin.x = 3100 } },
            { $0.change(2) { $0.frame.origin.x = 4450 } },
            // Minimized, in a hidden application, or closed and still listed.
            { desk in
                desk.change(2) { $0.frame.origin.x = 9000 }
                desk.notOpen = [2]
            },
            // A helper of an application.
            { $0.change(2) { $0.frame = CGRect(x: 9000, y: 0, width: 53, height: 48) } },
            { desk in
                desk.change(2) {
                    $0.frame.origin.x = 9000
                    $0.alpha = 0
                }
            },
        ]
        for (index, change) in changes.enumerated() {
            let desk = FakeDesk()
            change(desk)
            #expect(check(desk).status == 0, "\(index)")
        }
    }

    /// For example if macOS did not answer it in time.
    @Test func c8_noRescueFollowsADryRunThatCouldNotRun() {
        for rescue in 1...3 {
            for (output, status, reason) in [
                ("macOS did not answer. Nothing was moved.", 2, "macOS did not answer gather-windows"),
                ("No visible display was found.\nNothing was moved.", 2, "gather-windows could not run"),
                ("Warp may not control Mail, so its windows could not be checked.", 1, "may control only some applications"),
            ] {
                let desk = FakeDesk()
                var looks = 0
                desk.changeRun = { run, arguments in
                    guard arguments == ["--dry-run"] else { return }
                    looks += 1
                    if looks == rescue + 1 { run = Run(output: output, status: Int32(status), seconds: 9.5) }
                }
                let report = check(desk)
                #expect(desk.runs.count { $0.isEmpty } == rescue - 1)
                #expect(report.status == 2 && report.lines.contains { $0.contains(reason) }, "\(report.lines)")
                #expect(desk.kinds.isEmpty)
            }
        }
    }

    @Test func c8_noRescueFollowsADryRunThatChangedOrMissedSomething() {
        let faults: [Fault] = [
            .dryRunMovesAnother, .dryRunHidesTheOwnersWindow, .dryRunShowsTheOwnersWindow, .dryRunMovesTheLostWindow,
            .dryRunListsNothing, .dryRunCountsWrongly, .dryRunSaysZeroWithALostWindow, .dryRunUnminimizes,
            .dryRunOpensTheOwnersWindowAgain, .dryRunListsAnotherNumberWithoutASpace,
            .dryRunClosesAWindowThatIsNotInView, .dryRunCountsNothingWithALostWindow,
        ]
        for fault in faults {
            let desk = FakeDesk()
            desk.fault = fault
            _ = check(desk)
            // The one rescue before a test window was lost.
            #expect(desk.runs.count { $0.isEmpty } <= 1, "\(fault)")
            #expect(desk.runs.last == ["--dry-run"], "\(fault)")
        }
    }

    /// macOS removes a closed window from its list, or keeps it. The application does not report it either way.
    @Test func c3_noticesThatAMinimizedWindowWasClosed() {
        for staysListed in [false, true] {
            let desk = FakeDesk()
            desk.notOpen = [2]
            desk.beforeRun = { desk, _ in
                guard desk.runs.count == 3 else { return }
                if staysListed { desk.notReported = [2] } else { desk.list?.removeAll { $0.number == 2 } }
            }
            let report = check(desk)
            #expect(numbers("FAILED", in: report) == [3], "\(report.lines)")
            #expect(report.lines[2].contains("a window of Mail that was not in view is gone"))
            #expect(desk.runs == [["--dry-run"], ["--dry-run"], [], ["--dry-run"]])
        }
    }

    @Test func c3_tabsAndHelperWindowsMayDisappear() {
        let desk = FakeDesk()
        desk.notOpen = [2]
        desk.notReported = [2]
        desk.beforeRun = { desk, _ in if desk.runs.count == 3 { desk.list?.removeAll { $0.number == 2 } } }
        #expect(check(desk).status == 0)
    }

    /// Then nobody could tell whether one of its windows was closed.
    @Test func c8_stopsIfAnApplicationDoesNotSayWhichWindowsItHas() {
        let desk = FakeDesk()
        desk.notOpen = [2]
        desk.silent = [2]
        let report = check(desk)
        #expect(report.lines.first?.contains("Mail did not say which windows it has") == true, "\(report.lines)")
        #expect(report.status == 2 && desk.everOpened == 0 && desk.runs.isEmpty)

        // If it stops answering during a run, that is no proof that a window was closed.
        let later = FakeDesk()
        later.notOpen = [2]
        later.beforeRun = { desk, _ in if desk.runs.count == 3 { desk.silent = [2] } }
        let laterReport = check(later)
        #expect(numbers("FAILED", in: laterReport).isEmpty && laterReport.status == 2, "\(laterReport.lines)")
    }

    /// Whatever failed: here the time and a title. Also if the same fault was already seen in a rescue.
    @Test func c8_noRescueFollowsAFailedLook() {
        let faults: [(inout Run) -> Void] = [{ $0.seconds = 10.3 }, { $0.output += "\nmarker12345" }]
        for (index, spoil) in faults.enumerated() {
            let desk = FakeDesk()
            desk.changeRun = { run, arguments in
                if desk.runs.count == 3 || desk.runs.count == 4 && arguments == ["--dry-run"] { spoil(&run) }
            }
            #expect(check(desk).status == 1, "\(index)")
            #expect(desk.runs == [["--dry-run"], ["--dry-run"], [], ["--dry-run"]], "\(index)")
        }
    }

    @Test func c8_noRescueFollowsAnAcceptedUnknownOption() {
        let desk = FakeDesk()
        desk.fault = .acceptsAnything
        #expect(numbers("FAILED", in: check(desk, fullscreen: true)) == [5])
        #expect(desk.runs.last == ["--no-such-option"])
    }

    /// Two windows at the same place, both minimized. Then the application shows one of them, still outside.
    @Test func c8_aMinimizedWindowAtTheSamePlaceDoesNotExcuseAnOpenOne() {
        let desk = FakeDesk()
        desk.change(2) { $0.frame.origin.x = 9000 }
        var other = desk.list![1]
        other.number = 3
        desk.list?.append(other)
        desk.notOpen = [2, 3]
        desk.beforeRun = { desk, arguments in if desk.runs.count == 1 { desk.notOpen = [2] } }
        #expect(check(desk).lines.contains { $0.contains("outside every display: Mail.") })
        #expect(!desk.runs.contains([]))
    }

    @Test func c8_stopsAfterARescueThatMovedAWindowOfTheOwner() {
        let desk = FakeDesk()
        desk.fault = .movesTheOwnersWindow
        #expect(check(desk).status == 1)
        #expect(desk.runs == [["--dry-run"], ["--dry-run"], []])
    }

    @Test func c7_outputThatDidNotArriveCompletelyProvesNothing() {
        let desk = FakeDesk()
        desk.changeRun = { run, arguments in if arguments.isEmpty { run.outputIsComplete = false } }
        let report = check(desk)
        #expect(numbers("not run", in: report).contains(7) && !numbers("passed", in: report).contains(7))
        #expect(report.lines.contains { $0.contains("did not arrive completely") })
        #expect(report.status == 2)
    }

    @Test func c4_theTimeLimitIsExact() {
        for (seconds, status) in [(10.0, Int32(0)), (10.01, 1)] {
            let desk = FakeDesk()
            desk.changeRun = { run, arguments in if arguments.isEmpty { run.seconds = seconds } }
            let report = check(desk)
            #expect(report.status == status, "\(report.lines)")
            #expect(numbers("FAILED", in: report) == (status == 0 ? [] : [4]))
        }
    }

    @Test func c3_aSmallWindowOfTheOwnerCountsToo() {
        let desk = FakeDesk()
        desk.change(1) { $0.frame.size = CGSize(width: 80, height: 300) }
        desk.fault = .dryRunMovesAnother
        #expect(numbers("FAILED", in: check(desk)) == [3])
    }

    @Test func c8_looksAgainBeforeEachRescue() {
        // The test windows that are open before each rescue.
        for (rescue, opened) in [(1, 6), (2, 8), (3, 10)] {
            let desk = FakeDesk()
            desk.afterOpening = { desk in
                if desk.everOpened == opened { desk.change(1) { $0.frame.origin.x = 4450 } }
            }
            let report = check(desk)
            #expect(desk.runs.filter(\.isEmpty).count == rescue - 1)
            #expect(report.lines.contains { $0.contains("out of reach: Notes.") })
            #expect(report.status == 2)
            #expect(desk.kinds.isEmpty)
        }
    }

    @Test func c8_stopsIfAnApplicationDoesNotAnswer() {
        for (name, shown) in [("Mail", "Mail"), ("Private title", "an unknown application")] {
            let desk = FakeDesk()
            desk.doesNotAnswer = name
            let report = check(desk)
            #expect(report.lines.first?.contains("a window of: \(shown).") == true, "\(report.lines)")
            #expect(report.status == 2)
            #expect(desk.everOpened == 0)
            #expect(desk.said.isEmpty)
            #expect(desk.runs == [["--dry-run"]])
        }
    }

    @Test func opensNothingIfTheFirstStatusIsUnexplained() {
        let desk = FakeDesk()
        desk.fault = .saysOneWithNothingLost
        let report = check(desk)
        #expect(numbers("FAILED", in: report) == [5])
        #expect(report.status == 1)
        #expect(desk.everOpened == 0)
        #expect(desk.runs == [["--dry-run"]])
    }

    @Test func c8_stopsBeforeARescueIfAnApplicationStopsAnswering() {
        for rescue in 1...3 {
            let desk = FakeDesk()
            var looks = 0
            desk.beforeRun = { desk, arguments in
                guard arguments == ["--dry-run"] else { return }
                looks += 1
                if looks == rescue + 1 { desk.doesNotAnswer = "Mail" }
            }
            let report = check(desk)
            #expect(desk.runs.filter(\.isEmpty).count == rescue - 1)
            #expect(report.lines.contains { $0.contains("a window of: Mail.") })
            #expect(report.status == 2, "\(report.lines)")
            #expect(desk.kinds.isEmpty)
        }
    }

    @Test func anApplicationThatStopsAnsweringDuringARescueIsNotAFailure() {
        let desk = FakeDesk()
        desk.beforeRun = { desk, arguments in desk.doesNotAnswer = arguments.isEmpty ? "Mail" : nil }
        let report = check(desk)
        #expect(report.status == 2, "\(report.lines)")
        #expect(desk.runs.count == 3)
    }

    @Test func findsTheApplicationsWithProblems() {
        let output = """
            Moved 1 window to the main display:
              Notes: 1
            Mail did not answer, so its windows could not be checked.
            Safari does not report 1 window out of reach, so this command cannot move it. Quit Safari and open it again.
            Slack has 1 dialog or panel out of reach. This command does not move dialogs or panels.
            No window is out of reach.
            Skipped: 0 minimized, 0 fullscreen, 0 in hidden applications.
            Only the Spaces in view were checked. For a window on another Space, switch to it and run this again.
            """
        #expect(Run(output: output, status: 1, seconds: 1).applicationsWithProblems == ["Mail", "Safari", "Slack"])
    }

    @Test func stopsIfTheDisplaysChange() {
        for change in 1...7 {
            let desk = FakeDesk()
            desk.beforeRun = { desk, _ in
                guard desk.runs.count == change - 1 else { return }
                desk.screens.removeLast()
                desk.change(1) { $0.frame.origin.x -= 50 }
            }
            let report = check(desk)
            #expect(report.lines.contains("The displays changed, so the check ended early."))
            #expect(report.status == 2, "\(report.lines)")
            #expect(desk.runs.count == change)
            #expect(desk.kinds.isEmpty)
        }
    }

    @Test(arguments: WindowManager.allCases) func c8_stopsIfAWindowManagerStarts(_ manager: WindowManager) {
        let desk = FakeDesk()
        desk.beforeRun = { desk, _ in if desk.everOpened > 6 { desk.windowManagers = [manager] } }
        let report = check(desk)
        #expect(report.status == 2)
        #expect(numbers("not run", in: report) == Set(1...7))
        #expect(desk.runs.filter(\.isEmpty).count == 1)
        #expect(desk.kinds.isEmpty)
    }

    // MARK: Cases that cannot be set up

    @Test func aTestWindowThatDoesNotOpen() {
        for kind in [TestWindow.normal, .minimized, .hidden, .frozen, .fullscreen] {
            let desk = FakeDesk()
            desk.cannotOpen = kind
            let report = check(desk, fullscreen: true)
            #expect(report.status == 2, "\(kind)")
            #expect(report.lines.contains("The \(kind.rawValue) test window did not open."))
            #expect(desk.kinds.isEmpty)
        }
    }

    /// Back in reach, or with a strip of 20 points in view.
    @Test(arguments: [4000.0, 4480]) func whatMacOSDoesNotLeaveOutsideIsNotTried(x: Double) {
        for fault in [nil, Fault.rescuesSkippedWindowsThatAreOutside] {
            let desk = FakeDesk()
            desk.macOSPullsBackTo = x
            desk.fault = fault
            let report = check(desk)
            #expect(numbers("not run", in: report) == [1, 6], "\(report.lines)")
            #expect(numbers("passed", in: report) == [2, 3, 4, 5, 7])
            #expect(report.status == 2)
        }
    }

    @Test func aFrozenApplicationThatRecoversProvesNothing() {
        let desk = FakeDesk()
        desk.frozenRecovers = true
        let report = check(desk)
        #expect(numbers("not run", in: report) == [4])
        #expect(report.status == 2)
    }

    // MARK: Settings, story S1.08

    @Test func settings_c3_theCheckUsesThem() throws {
        let standard = FakeDesk()
        #expect(!check(standard, fullscreen: true).lines.contains("Changed settings:"))
        #expect(standard.limits == [.seconds(10)])
        #expect(Set(standard.waits) == [.milliseconds(500), .milliseconds(100), .milliseconds(1500)])

        let desk = FakeDesk()
        let settings = try Settings(json: Data("""
            { "check.rescueTime": 12.5, "check.pauseAfterRescue": 0.6, "check.pauseBetweenWindowLists": 0.2,
              "check.fullscreenCloses": 3 }
            """.utf8))
        let report = check(desk, fullscreen: true, settings: settings)
        #expect(report.status == 0 && desk.limits == [.milliseconds(12_500)])
        #expect(Set(desk.waits) == [.milliseconds(600), .milliseconds(200), .seconds(3)])
        #expect(report.lines[3].contains("of 12.5 s at most"))
        #expect(report.lines.suffix(5) == [
            "Changed settings:", "  check.rescueTime: 12.5 s, default 10 s", "  check.fullscreenCloses: 3 s, default 1.5 s",
            "  check.pauseAfterRescue: 0.6 s, default 0.5 s", "  check.pauseBetweenWindowLists: 0.2 s, default 0.1 s",
        ])
    }

    /// A short time can be the reason why an application did not answer.
    @Test func settings_c8_namesThemEvenIfNothingWasOpened() throws {
        let desk = FakeDesk()
        desk.doesNotAnswer = "Notes"
        let report = check(desk, settings: try Settings(json: Data(#"{ "rescue.request": 0.1 }"#.utf8)))
        #expect(report.status == 2 && desk.everOpened == 0)
        #expect(report.lines.suffix(3) == [
            "No test window was opened and nothing was moved.", "Changed settings:", "  rescue.request: 0.1 s, default 1 s",
        ])
    }

    @Test(arguments: [("{}", 2), (#"{ "check.windowCloses": 4 }"#, 4)])
    func settings_c3_waitsForAClosedWindow(_ json: String, _ seconds: Int) throws {
        let desk = FakeDesk()
        desk.neverForgetsClosedWindows = true
        let report = check(desk, settings: try Settings(json: Data(json.utf8)))
        #expect(report.lines.contains("macOS still lists a test window that was closed."))
        #expect(desk.waits.filter { $0 == .milliseconds(100) }.reduce(.zero, +) == .seconds(seconds))
    }

    // MARK: What is out of reach

    @Test func outOfReach() {
        let screens = [FakeDesk.main, FakeDesk.right]
        func isLost(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Bool {
            screens.areOutOfReach(CGRect(x: x, y: y, width: width, height: height))
        }
        #expect(!isLost(4400, 100, 400, 300))
        #expect(isLost(4401, 100, 400, 300))
        #expect(isLost(100, -270, 400, 399))
        #expect(!isLost(100, -270, 400, 400))
        #expect(!isLost(4440, 100, 60, 300))
        #expect(isLost(4441, 100, 60, 300))
        // 99 points on each of two displays are not enough.
        #expect(isLost(2901, 100, 198, 300))
        #expect(isLost(6000, 100, 400, 300))
    }

    @Test func theParkingDisplayIsTheSameAsInTheRescueCommand() {
        #expect(Screen.parkingVendor == ParkingDisplay.vendor)
        #expect(Screen.parkingProduct == ParkingDisplay.product)
        let parking = Screen(
            frame: CGRect(x: 0, y: 0, width: 900, height: 900), usable: CGRect(x: 0, y: 0, width: 900, height: 900),
            isMain: false, vendor: Screen.parkingVendor, product: Screen.parkingProduct)
        #expect([parking].areOutOfReach(CGRect(x: 100, y: 100, width: 300, height: 300)))
    }

    /// The two programs share no code on purpose, so a changed wording would go unnoticed.
    @Test func theWordingThatTheCheckLooksForIsWhatGatherWindowsSays() throws {
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        func text(_ path: String) throws -> String {
            try String(contentsOf: project.appending(path: "Sources/\(path).swift"), encoding: .utf8)
        }
        let wordings = [
            ("OmniSpaceParkCore/Report", "CheckCore/Readiness", ["macOS did not answer", " may not control ", "macOS gave no complete window list"]),
            ("OmniSpaceParkCore/Report", "CheckCore/ManyCheck", ["Moved", "but not wholly", " did not answer", "macOS gave no complete window list", "The displays changed during this run"]),
            ("OmniSpaceParkCore/ParkingTest", "CheckCore/ManyCheck", ["Adding the parking display", "Hiding ", "Watching for windows"]),
            ("OmniSpaceParkCore/ParkingReport", "CheckCore/ManyCheck", ["1. ", "2. ", "3. ", "Parking display: ", "On the way back", ": yes"]),
        ]
        for (tool, check, texts) in wordings {
            let (said, looked) = (try text(tool), try text(check))
            for wording in texts { #expect(said.contains(wording) && looked.contains(wording), "\(wording)") }
        }
    }
}
