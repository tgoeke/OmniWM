import CoreGraphics
import OmniSpaceParkSettings
import Testing

@testable import CheckCore
@testable import OmniSpaceParkCore

/// With what the two tools really print. If a line of theirs changes, this says which one the check must learn.
@Suite struct KnownLinesTests {
    private static let program = "/tools/gather-windows"
    private let known = KnownLines(names: ["Notes", "Mail (Beta)", "Main", "LG Ultra HD", program, "/saved.json"], lines: [])
    private let notes = Application(pid: 1, name: "Notes", bundleID: nil, isHidden: false, isBackground: false)
    private let mail = Application(pid: 2, name: "Mail (Beta)", bundleID: nil, isHidden: false, isBackground: false)
    private let place = CGRect(x: -10.5, y: 20, width: 300, height: 200)

    private func unknown(_ lines: [String]) -> [String] {
        lines.flatMap { $0.split(separator: "\n").map(String.init) }.filter { !known.contains($0) }
    }

    @Test func c8_knowsWhatGatherWindowsPrints() {
        for applications in [[notes], [notes, notes, mail]] {
            var findings = Findings()
            (findings.lost, findings.toMove, findings.moved, findings.misfit) = (1, applications, applications, applications)
            (findings.stuck, findings.unconfirmed, findings.unchecked) = (applications, applications, applications)
            (findings.leftBehind.unreported, findings.leftBehind.maybeSheets) = (applications, applications)
            (findings.leftBehind.dialogs, findings.leftBehind.lostMeanwhile) = (applications, applications)
            (findings.hasWindowList, findings.displaysChanged) = (false, true)
            #expect(unknown(Report(findings, options: GatherOptions(), targetIsMain: true).lines) == [])
            findings.forbidden = Set(applications)
            findings.terminal = applications.count == 1 ? nil : "Notes"
            for isDryRun in [false, true] {
                var options = GatherOptions()
                options.dryRun = isDryRun
                for isMain in [false, true] {
                    #expect(unknown(Report(findings, options: options, targetIsMain: isMain).lines) == [])
                    #expect(unknown(Report(Findings(), options: options, targetIsMain: isMain).lines) == [])
                }
            }
        }
        #expect(unknown(Report.noPermission(terminal: "Notes").lines + Report.noPermission(terminal: nil).lines) == [])
        #expect(unknown(Report.areRunning(WindowManager.allCases).lines + Report.noDisplay.lines) == [])
    }

    private func display(_ name: String, _ x: CGFloat, rate: Double = 59.95) -> ConnectedDisplay {
        ConnectedDisplay(
            id: 1, key: name, name: name, vendor: 1, product: 1, serial: 1, isMain: x == 0,
            state: ConnectedDisplay.State(
                frame: CGRect(x: x, y: 0, width: 1000, height: 1000), pixels: CGSize(width: 2000, height: 2000),
                refreshRate: rate, isMirror: rate == 0))
    }

    private func report(
        _ windows: [TestedWindow] = [], stop: Stop? = nil, shifts: [Shift] = [], end: [ConnectedDisplay]? = nil,
        notCompared: [String] = [], isGone: Bool = true, parking: ConnectedDisplay? = nil, sleepNotes: [String] = [],
        savedNote: String? = nil
    ) -> [String] {
        let start = [display("Main", 0), display("LG Ultra HD", 1000)]
        return ParkingReport(
            ParkingResults(
                stop: stop, windows: windows, areOwnWindows: false, appTrial: nil, start: start, end: end ?? start,
                notCompared: notCompared, shifts: shifts, isPutBackChosen: stop == nil, isGone: isGone, parking: parking,
                gatherWindows: Self.program, sleepNotes: sleepNotes, savedNote: savedNote, changedSettings: [],
                ended: .seconds(90))
        ).lines
    }

    @Test func c8_knowsWhatParktestPrintsAboutWindows() {
        var windows: [TestedWindow] = []
        let window = ChosenWindow(number: 1, pid: 1, application: "Mail (Beta)", frame: place)
        let ends: [WindowState?] = [nil, .notShown, .notReported(place), .noAnswer, .noPlace, .gone, .open(place)]
        for end in ends {
            for final in [nil, place, place.offsetBy(dx: 50, dy: 0)] {
                for isBack in [false, true] {
                    var tested = TestedWindow(window: window, home: display("Main", 0), target: place)
                    windows.append(tested)
                    (tested.parkedAt, tested.end, tested.final, tested.hasReturned) = (.zero, end, final, isBack)
                    windows.append(tested)
                    (tested.hiddenSince, tested.hiddenUntil) = (.zero, .seconds(20.04))
                    windows.append(tested)
                    (tested.drift, tested.changedSize, tested.seenOn) = (3.456, CGSize(width: 1, height: 2), ["Main", "LG Ultra HD"])
                    (tested.wasUnseen, tested.wasTaken, tested.sizeOnReturn) = (true, true, CGSize(width: 1, height: 2))
                    windows.append(tested)
                    tested.target = tested.target.offsetBy(dx: 9, dy: 0)
                    (tested.wasAskedBack, tested.hiddenSince) = (true, nil)
                    windows.append(tested)
                }
            }
        }
        #expect(unknown(report(windows)) == [])
    }

    /// The check reads the line of a window that keeps moving itself, so this is what `parktest` really prints.
    @Test(arguments: [2, 5])
    func c8_knowsWhatParktestPrintsAboutAWindowThatMovesItself(times: Int) throws {
        let line = String.leftInView("Mail (Beta)", window: 4014, times: times, at: place)
        #expect(unknown([line]) == [])
        let move = try #require(SelfMove(line))
        #expect(move.application == "Mail (Beta)" && move.number == 4014 && move.frame == place)

        let window = ChosenWindow(number: 1, pid: 1, application: "Mail (Beta)", frame: .zero)
        var tested = TestedWindow(window: window, home: display("Main", 0), target: .zero)
        (tested.parkedAt, tested.wasAskedBack, tested.end, tested.final) = (.zero, true, .open(place), place)
        for time in 0..<times {
            _ = tested.selfMoves.see(.zero, at: .seconds(2 * time), target: .zero, most: times)
            _ = tested.selfMoves.see(place, at: .seconds(2 * time + 1), target: .zero, most: times)
        }
        let lines = report([tested])
        #expect(lines.contains { $0.contains("It moved away by itself \(times) time") } && unknown(lines) == [])
    }

    @Test func c8_knowsWhatParktestPrintsAboutTheDisplaysAndTheEnd() {
        let stops: [Stop] = [
            .notSaved, .slept, .unsteadyAfterSleep(waited: .seconds(120)), .requested, .displaysMoved,
            .displaysMovedDuringInput, .putBackFailed, .displaysChanged, .displaysUnsteady, .displaysNotListed,
            .notCreated, .neverAppeared, .wrongNumbers, .notPlaced, .misplaced(place), .mirrored, .parkingDisplayChanged,
            .noAnswer(application: "Notes"), .windowClosed(application: "Notes"), .notHidden(application: "Notes"),
        ]
        let original = display("LG Ultra HD", 1000)
        let states: [ConnectedDisplay.State?] = [nil, display("", 2920).state, display("", 0, rate: 0).state]
        var shifts: [Shift] = []
        for state in states {
            for step in [nil, .adding, .placing, .removing, .sleeping] as [DisplayStep?] {
                for (end, isPutBack) in [(nil, false), (.seconds(3), false), (.seconds(3), true)] as [(Duration?, Bool)] {
                    shifts.append(
                        Shift(
                            original: original, seen: state, latest: state, start: .zero, end: end, step: step,
                            laterStep: step == nil ? .placing : nil, wasPutBack: isPutBack))
                }
            }
        }
        let moved = [display("Main", 0), display("LG Ultra HD", 1000, rate: 0)]
        for stop in stops.map(Optional.some) + [nil] {
            #expect(unknown(report(stop: stop)) == [])
            #expect(unknown(report(stop: stop, shifts: shifts, end: moved)) == [])
        }
        var lost = TestedWindow(
            window: ChosenWindow(number: 1, pid: 1, application: "Notes", frame: place), home: original, target: place)
        lost.end = .noAnswer
        var parking = display(ParkingDisplay.name, 0)
        for hasName in [true, false] {
            parking.hasName = hasName
            let lines = report(
                [lost], end: [display("Main", 0)], notCompared: ["Main", "LG Ultra HD"], isGone: false, parking: parking,
                savedNote: .savedNotDeleted("/saved.json"))
            #expect(unknown(lines) == [])
        }
        #expect(unknown(report(end: moved + [display("Notes", 5000)])) == [])
    }

    /// Those that it prints meanwhile, and its reasons not to start.
    @Test func c8_knowsTheOtherLinesOfParktest() throws {
        #expect(unknown([
            "Adding the parking display. The screens may blink.", "Hiding 1 window for 20 seconds. Press Ctrl-C to stop.",
            "Hiding 214 windows for 1 minute. Press Ctrl-C to stop.",
            "Not hidden, because they are not ordinary windows or could not be identified: Mail (Beta) (2), Notes (1).",
            "Not hidden, because no display shows a usable piece of them. gather-windows can bring them back: Notes (1).",
            "macOS moved windows because of the parking display. Returning them again: Mail (Beta), Notes.",
            "Watching for windows that macOS moves late. Do not touch anything yet.",
            "Stopping. The windows return or close first, and then the parking display is removed.",
            "The Mac slept, or is about to. Nothing is moved until the displays are steady.",
            "The Mac slept for 12.3 seconds.", "macOS announced sleep, but the Mac did not sleep.",
            "The displays did not become steady within 2 minutes.", "After that, the windows were here:",
            "  Notes from Main: closed, minimized or hidden", "  Notes from Main: at (1, 2), 3 x 4 points, on LG Ultra HD",
            "  Notes from Main: at (1, 2), 3 x 4 points, on OmniSpaceWM Parking",
            "  Notes from Main: at (1, 2), 3 x 4 points, on no display",
            "Notes did not answer.", "No ordinary window is in view.", "macOS gave no window list.",
            "The displays changed or the Mac slept at the end, so the place of every window is still saved. Run parktest "
                + "restore to try again.",
            "The place of each window that is not back is still saved. Run parktest restore to try again.",
            "The log of this run is not complete: /saved.json/20261225T101112.123Z-parktest-4242.log",
        ]) == [])
        #expect(unknown(ParkingReport.refused([.noPlace] + WindowManager.allCases.map(String.isRunning)).lines) == [])
        #expect(unknown(["OmniSpaceWM is running, and it would move the windows. Quit OmniWM first."]).count == 1)
        #expect(unknown([String.numbersTaken(by: display("Main", 0))]) == [])
        for reason in [
            "it is not an ordinary file", "it belongs to another account", "it is larger than 1000000 bytes",
            "this account may not open it", "macOS gave error 5", "their folder is a link", "something else has the name of their folder",
            "a link to their folder leads to nothing", "it was moved or deleted just now",
        ] {
            let lines = SavedFile.unreadable(Unreadable(reason: reason)).reasonToStay(at: "/saved.json")
            #expect(try #require(lines).count == 4 && unknown(lines ?? []) == [])
        }
        #expect(unknown([
            .savedDamaged + " Run parktest restore first.", .savedBeforeRestart + " Run parktest restore first.", .macStartUnknown,
            .testWindowOpen, .savedReplaced("/saved.json"),
        ]) == [])
        #expect(unknown(SavedFile.otherVersion(1).reasonToStay(at: "/saved.json") ?? ["none"]) == [])
    }

    @Test(arguments: [("Notes", true), ("Mail (Beta)", true), ("Private", false), ("Private Notes", false)])
    func c8_knowsAWindowThatMovedItself(application: String, isKnown: Bool) throws {
        let line = "\(application) moved its window 12 back by itself 5 times, so it was left there. It is in view at (-10.5, 20), 300 x 200 points."
        #expect(known.contains(line) == isKnown)
        let move = try #require(SelfMove(line))
        #expect(move.application == application && move.number == 12 && move.frame == place)
        #expect(!known.contains(line + " Private") && SelfMove(line + " Private") == nil)
    }

    @Test(arguments: [
        "Private budget draft", "Private did not answer.", "  Private: 2", "Notes did not answer. Private", " Notes: 2",
        "Not hidden, because they are not ordinary windows or could not be identified: Notes (1), Private (1).",
        "  Notes from Private: not tested", "Hiding Private windows for 20 seconds. Press Ctrl-C to stop.", "",
        "The log of this run is not complete: /saved.json/Private.log", "1. Did the windows stay where they were put? Private",
    ])
    func c8_knowsNothingElse(_ line: String) { #expect(!known.contains(line)) }

    @Test func c8_knowsTheChangedSettings() {
        let line = "  parking.timeHidden: 30 s, default 20 s"
        #expect(!known.contains(line) && KnownLines(names: [], lines: [line]).contains(line))
        #expect(!KnownLines(names: [], lines: []).contains(" did not answer."))
    }
}
