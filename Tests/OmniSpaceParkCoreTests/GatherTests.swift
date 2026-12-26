import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// The numbers are those of the acceptance criteria in story S1.02.
@Suite struct GatherTests {
    @Test func c1_bringsBackAWindowPastAnEdge() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        let report = try gather(on: mac)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
        #expect(report.status == 0)
        #expect(report.lines.starts(with: ["Moved 1 window to the main display:", "  Notes: 1"]))
    }

    @Test func c1_keepsTheSizeWhenTheScaleChanges() throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.add(notes, lost)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
        let place = CGPoint(x: 0, y: 30)
        #expect(mac.requests == [.position(0, place), .size(0, lost.size), .position(0, place)])
    }

    @Test func c1_keepsTheSizeWhenItChangesLater() throws {
        let mac = FakeMac(behaviors: [1: .shrinksLater])
        mac.add(notes, lost)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    @Test func c2_bringsBackAWindowFromTheParkingDisplay() throws {
        let mac = FakeMac(displays: desk + [parking])
        mac.add(notes, rect(5200, 2000, 800, 600))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    @Test func c3_leavesReachableWindowsAlone() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.add(safari, lost)
        // Reachable, although most of it is out of view.
        mac.add(safari, rect(4952, 500, 800, 600))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames[0] == inView && mac.frames[2] == rect(4952, 500, 800, 600))
        #expect(mac.requests == [.position(1, CGPoint(x: 0, y: 30))])
    }

    @Test(.timeLimit(.minutes(1))) func c1_bringsBackManyWindows() throws {
        let mac = FakeMac()
        for index in 0..<200 { mac.add(index % 2 == 0 ? notes : safari, rect(6000, Double(index), 1400, 1860)) }
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames.count == 200 && mac.frames.allSatisfy { rect(0, 30, 3360, 1860).contains($0) })
    }

    @Test func c4_keepsRescuedWindowsApart() throws {
        let mac = FakeMac()
        mac.add(safari, lost)
        mac.add(notes, lost)
        mac.add(safari, lost)
        #expect(try gather(on: mac).status == 0)
        // The window at the back comes first, so the ones in front do not cover its title bar.
        #expect(mac.frames.map(\.origin) == [CGPoint(x: 60, y: 90), CGPoint(x: 30, y: 60), CGPoint(x: 0, y: 30)])
        #expect(mac.frames.allSatisfy { mainArea.contains($0) })
    }

    /// As seen in the demo: a window as high as the display covered a smaller one completely.
    @Test func c4_aHighWindowIsMovedOnlyToTheSide() throws {
        let mac = FakeMac()
        mac.add(safari, rect(5051, 0, 800, 600))
        mac.add(notes, rect(5051, 0, 2160, 1860))
        mac.add(safari, rect(5051, 0, 1692, 1290))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(60, 90, 800, 600), rect(30, 30, 2160, 1860), rect(0, 30, 1692, 1290)])
    }

    /// docs/gather-windows.md states this limit. Both windows are in view, so nothing is lost.
    @Test func c4_aRescuedWindowCanCoverAnotherOne() throws {
        let full = FakeMac()
        full.add(notes, rect(5051, 0, 3360, 1860))
        full.add(safari, rect(5051, 0, 3360, 1860))
        #expect(try gather(on: full).status == 0)
        #expect(full.frames == [mainArea, mainArea])

        let twice = FakeMac()
        twice.add(notes, lost)
        #expect(try gather(on: twice).status == 0)
        twice.add(safari, lost)
        #expect(try gather(on: twice).status == 0)
        #expect(twice.frames == [rect(0, 30, 800, 600), rect(0, 30, 800, 600)])
    }

    @Test func c5_fitsAWindowThatIsTooLarge() throws {
        for behavior in [FakeMac.Behavior.normal, .refusesUntilItFits] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, rect(5051, 0, 4000, 1000))
            #expect(try gather(on: mac).status == 0)
            #expect(mac.frames == [rect(0, 30, 3360, 1000)])
        }
    }

    /// 640 points of the first one stay out of view, and the second one is much smaller than it could be.
    @Test(arguments: [FakeMac.Behavior.refusesToShrink, .staysSmall])
    func c5_aWindowThatDoesNotFitIsNoSuccess(behavior: FakeMac.Behavior) throws {
        for arguments in [[], ["--all"]] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, rect(5051, 0, 4000, 1000))
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.starts(with: [
                "Moved 1 window to the main display, but not wholly into view, or with the wrong size:", "  Notes: 1",
            ]))
            #expect(mac.frames[0].origin == CGPoint(x: 0, y: 30))
        }
    }

    @Test func c5_acceptsASizeThatIsRounded() throws {
        let mac = FakeMac(behaviors: [1: .roundsItsSize])
        mac.add(notes, rect(5051, 0, 4000, 1000))
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 3357, 988)])
    }

    @Test func c6_usesTheLargestVisibleDisplay() throws {
        var main = parking
        main.isMain = true
        var center = center
        center.isMain = false
        let mac = FakeMac(displays: [main, right, center])
        mac.add(notes, rect(5200, 2000, 800, 600))
        let report = try gather(on: mac)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
        #expect(report.lines[0] == "Moved 1 window to the largest visible display:")
    }

    @Test func c6_needsAVisibleDisplay() throws {
        let mac = FakeMac(displays: [parking])
        mac.add(notes, lost)
        #expect(try gather(on: mac).status == 2)
        #expect(mac.requests.isEmpty)
    }

    @Test func c7_gathersEverything() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.add(safari, lost)
        mac.add(notes, rect(3000, 200, 800, 600))
        mac.add(notes, rect(200, 200, 800, 600))
        mac.add(notes, inView, kind: .other)
        #expect(try gather(["--all"], on: mac).status == 0)
        #expect(mac.frames[..<4].allSatisfy { mainArea.contains($0) })
        // Already there, and not an ordinary window.
        #expect(mac.frames[3] == rect(200, 200, 800, 600) && mac.frames[4] == inView)
        #expect(try gather(["--all"], on: mac).lines[0] == "Every window is already on the main display.")
    }

    @Test(arguments: [[], ["--all"]]) func c8_looksWithoutTouching(more: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, inView)
        mac.add(safari, lost)
        let before = mac.frames
        let report = try gather(["--dry-run"] + more, on: mac)
        #expect(mac.requests.isEmpty && mac.frames == before)
        let safariCount = more.isEmpty ? 1 : 2
        #expect(report.lines.starts(with: [
            "Would move \(safariCount + 1) windows to the main display:", "  Notes: 1", "  Safari: \(safariCount)",
        ]))
        #expect(report.status == 1)
    }

    @Test(arguments: [[], ["--all"]]) func c9_skipsWindowsThatAreHiddenOnPurpose(arguments: [String]) throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, safari, mail])
        mac.add(notes, lost, kind: .minimized)
        mac.add(notes, lost, kind: .minimized)
        mac.add(safari, right.frame, kind: .fullscreen)
        for _ in 0..<3 { mac.add(mail, lost) }
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.lines.contains("Skipped: 2 minimized, 1 fullscreen, 3 in hidden applications."))
        #expect(report.status == 0)
    }

    @Test(arguments: [
        ("OmniSpaceWM", "works.summitcode.omnispacewm"), ("OmniWM", "com.barut.OmniWM"), ("OmniWM", "com.barut.OmniWM.dev"),
    ])
    func c10_doesNotFightAWindowManager(name: String, id: String) throws {
        // The name comes from the identifier, not from what the application calls itself.
        let mac = FakeMac(applications: [notes, app(9, "Another name", id: id, background: true)])
        mac.add(notes, lost)
        for arguments in [[], ["--all"], ["--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 2)
            #expect(report.lines == [
                "\(name) is running, and it would move the windows again.", "Quit \(name) first, or use --force.", "Nothing was moved.",
            ])
        }
        #expect(mac.requests.isEmpty)
        #expect(try gather(["--force"], on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    @Test func c10_namesBothWindowManagers() throws {
        let managers = WindowManager.allCases.map { app(9, "x", id: $0.bundleIDs[0]) }
        let report = try gather(on: FakeMac(applications: [notes] + managers))
        #expect(report.lines.filter { $0.contains("is running") }.map { $0.prefix(8) } == ["OmniSpac", "OmniWM i"])
        // Something that only begins like one of them.
        let others = ["works.summitcode.omnispacewm.test-windows", "com.barut.OmniWMx"].map { app(9, "OmniWM", id: $0) }
        #expect(try gather(on: FakeMac(applications: others)).status == 0)
    }

    @Test(arguments: [FakeMac.Behavior.frozen, .neverAnswers])
    func c11_doesNotWaitForAFrozenApplication(behavior: FakeMac.Behavior) throws {
        let mac = FakeMac(behaviors: [2: behavior])
        defer { mac.thaw() }
        mac.add(safari, lost)
        mac.add(notes, lost)
        let time = try ContinuousClock().measure {
            let report = try gather(on: mac, limits: short)
            #expect(report.status == 1)
            #expect(report.lines.contains("Safari did not answer, so its windows could not be checked."))
            #expect(report.lines.contains("  Notes: 1"))
        }
        #expect(time < .seconds(5))
        #expect(mac.frames == [lost, rect(0, 30, 800, 600)])
    }

    @Test func c11_limits() {
        let limits = Limits(Settings())
        #expect(limits.request == .seconds(1) && limits.whole == .seconds(8))
        // A slow application leaves time for the others.
        #expect(limits.moving - limits.reading >= .seconds(3) && limits.moving < limits.whole)
        #expect(limits.whole + limits.lastLook < limits.watchdog && limits.watchdog < .seconds(10))
    }

    /// Nothing is asked after the time limit. But a request that was already sent cannot be taken back, so the
    /// output must not say that the window did not move.
    @Test func c11_aLateAnswerLeadsToNoOtherRequest() async throws {
        let mac = FakeMac(behaviors: [1: .neverAnswers, 2: .stuckWhenMoved])
        mac.add(notes, lost)
        mac.add(safari, lost)
        mac.add(safari, lost)
        let report = try gather(on: mac, limits: short)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "Could not finish with 2 windows in time. They may have moved, or may still move:", "  Safari: 2",
        ]))
        #expect(mac.frames == [lost, lost, lost])
        let before = mac.requests
        #expect(before.count == 1)
        mac.thaw()
        try await Task.sleep(for: .milliseconds(200))
        #expect(mac.requests == before)
        // The one request that was sent, and only that one, is carried out late.
        #expect(mac.frames.filter { $0 == lost }.count == 2 && mac.frames.contains { mainArea.contains($0) })
    }

    /// The numbers only help to tell windows apart. All of them would take twice the time for reading.
    @Test func c11_slowNumbersDoNotStopARescue() throws {
        let mac = FakeMac(numberTakes: 0.1)
        for _ in 0..<20 { mac.add(notes, lost) }
        var limits = Limits(Settings())
        limits.reading = .seconds(1)
        limits.request = .milliseconds(400)
        limits.settle = .zero
        let report = try gather(on: mac, limits: limits)
        #expect(report.status == 0 && report.lines.contains("  Notes: 20"), "\(report.text)")
    }

    @Test func c11_ignoresAnApplicationThatHasEnded() throws {
        let mac = FakeMac(ended: [2])
        #expect(try gather(on: mac).status == 0)
    }

    @Test func c11_namesASilentHelperOnlyIfItHasAWindow() throws {
        let helper = app(3, "Helper", background: true)
        let mac = FakeMac(applications: [notes, helper], behaviors: [3: .frozen])
        #expect(try gather(on: mac).status == 0)
        mac.add(helper, inView)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("Helper did not answer"))
    }

    /// Somebody chose only some applications for the terminal.
    @Test func c12_saysWhichApplicationsTheTerminalMayNotControl() throws {
        let helper = app(3, "Helper", background: true)
        for terminal in ["Warp", nil] {
            let mac = FakeMac(
                applications: [notes, safari, helper], behaviors: [2: .forbidden, 3: .forbidden], terminalName: terminal)
            mac.add(notes, lost)
            mac.add(safari, lost)
            let report = try gather(on: mac)
            #expect(report.status == 1 && report.lines.contains("  Notes: 1"))
            let start = terminal ?? "The application that runs this command"
            #expect(report.lines.contains("\(start) may not control Safari, so its windows could not be checked."))
            #expect(!report.text.contains("did not answer") && !report.text.contains("Helper"), "\(report.text)")
            #expect(mac.frames == [rect(0, 30, 800, 600), lost])
            mac.add(helper, inView)
            #expect(try gather(["--dry-run"], on: mac).text.contains("\(start) may not control Helper, so its"))
        }
    }

    @Test func c12_tellsAForbiddenApplicationFromAFrozenOne() throws {
        let report = try gather(on: FakeMac(behaviors: [1: .frozen, 2: .forbidden]))
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "Notes did not answer, so its windows could not be checked.",
            "Warp may not control Safari, so its windows could not be checked.",
        ]), "\(report.text)")
    }

    @Test(arguments: [[], ["--dry-run"], ["--force", "--all"]])
    func c12_explainsAMissingPermission(arguments: [String]) throws {
        let mac = FakeMac(isTrusted: false)
        mac.add(notes, lost)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 2)
        #expect(report.text.contains("Warp needs permission to control other applications"))
        #expect(report.text.contains("System Settings > Privacy & Security > System & App Protection Override"))
        #expect(mac.requests.isEmpty)
        #expect(try gather(on: FakeMac(isTrusted: false, terminalName: nil)).text.contains("application that runs"))
    }

    @Test func c13_nothingToDo() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        for arguments in [[], ["--dry-run"], ["--all", "--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 0)
            #expect(report.text.contains("Only the Spaces in view were checked."))
        }
    }

    @Test(arguments: [FakeMac.Behavior.ignoresMoves, .movesBack])
    func c13_judgesWhereTheWindowReallyIs(behavior: FakeMac.Behavior) throws {
        for (frame, arguments) in [(lost, []), (inView, ["--all"]), (rect(3000, 200, 800, 600), ["--all"])] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, frame)
            mac.add(safari, lost)
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.starts(with: [
                "Moved 1 window to the main display:", "  Safari: 1", "Could not move 1 window:", "  Notes: 1",
            ]))
        }
    }

    /// One of its 60 points is behind the menu bar, so it is out of reach before and after.
    @Test func c13_aWindowThatIsStillOutOfReachWasNotMoved() throws {
        let mac = FakeMac(behaviors: [1: .ignoresMoves])
        mac.add(notes, rect(500, 29, 800, 60))
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.lines.starts(with: ["Could not move 1 window:", "  Notes: 1"]))
    }

    @Test func c13_waitsForAWindowThatMovesBackLater() throws {
        #expect(Limits(Settings()).settle >= Settings().time(.testAppsPauseBeforeFightingBack) * 2)
        let mac = FakeMac(behaviors: [1: .movesBackLater])
        mac.add(notes, lost)
        var limits = Limits(Settings())
        limits.settle = .milliseconds(60)
        let report = try gather(on: mac, limits: limits)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: ["Could not move 1 window:", "  Notes: 1"]))
        // It does not fight the application.
        #expect(mac.frames == [lost])
    }

    /// The first look after the move is fine, but the last one gets no answer.
    @Test func c13_onlyTheLastLookCounts() throws {
        let mac = FakeMac(behaviors: [1: .movesBackAndStopsAnswering])
        mac.add(notes, lost)
        mac.add(safari, lost)
        let report = try gather(on: mac)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "Moved 1 window to the main display:", "  Safari: 1",
            "Could not finish with 1 window in time. It may have moved, or may still move:", "  Notes: 1",
        ]))
    }

    /// Another application can be slow, and meanwhile the owner goes on working.
    @Test func c3_leavesAWindowAloneThatIsInViewAgain() throws {
        for (place, arguments) in [(inView, []), (rect(200, 200, 800, 600), ["--all"])] {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.beforeMoving { $0.change(0) { $0.frame = place } }
            let report = try gather(arguments, on: mac)
            #expect(mac.requests.isEmpty && mac.frames == [place])
            #expect(report.status == 0 && !report.text.contains("Moved"))
        }
    }

    /// The owner took the window to another place and gave it another size, right after the first request or
    /// just before the last look.
    @Test func c3_doesNotUndoWhatTheOwnerDid() throws {
        let place = CGPoint(x: 0, y: 30)
        for behavior in [FakeMac.Behavior.normal, .isTakenElsewhereLater] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, lost)
            if behavior == .normal { mac.afterFirstMove { $0.change(0) { $0.frame = elsewhere } } }
            _ = try gather(on: mac)
            #expect(mac.requests == [.position(0, place)] && mac.frames == [elsewhere])
        }
    }

    @Test func c9_leavesAWindowAloneThatWasHiddenMeanwhile() throws {
        let changes: [(@Sendable (FakeMac) -> Void, String)] = [
            ({ @Sendable in $0.hide(notes) }, "0 minimized, 0 fullscreen, 1 in hidden applications"),
            ({ @Sendable in $0.change(0) { $0.kind = .minimized } }, "1 minimized, 0 fullscreen, 0 in hidden applications"),
            ({ @Sendable in $0.change(0) { ($0.kind, $0.frame) = (.fullscreen, right.frame) } }, "0 minimized, 1 fullscreen, 0 in hidden applications"),
        ]
        for (change, counts) in changes {
            let mac = FakeMac()
            mac.add(notes, lost)
            mac.beforeMoving(change)
            let report = try gather(on: mac)
            #expect(mac.requests.isEmpty)
            #expect(report.status == 0 && report.text.contains("Skipped: \(counts)."), "\(report.text)")
        }
    }

    /// Each request takes time from the windows of a slow application.
    @Test func c11_asksOnlyOnceIfAnApplicationIsHidden() throws {
        let mac = FakeMac()
        for _ in 0..<5 { mac.add(notes, lost) }
        mac.add(safari, lost)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.hiddenReads == 2)
    }

    @Test func c5_usesTheSizeThatTheWindowHasNow() throws {
        let mac = FakeMac()
        mac.add(safari, lost)
        mac.add(notes, lost)
        mac.beforeMoving { $0.change(0) { $0.frame.size = CGSize(width: 3350, height: 700) } }
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(10, 60, 3350, 700), rect(0, 30, 800, 600)])
    }

    @Test(arguments: [[], ["--all"]]) func c6_movesNothingToADisplayThatIsGone(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, lost)
        mac.beforeMoving { $0.changeDisplays() }
        let report = try gather(arguments, on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.status == 1 && report.lines[0].hasPrefix("The displays changed during this run"))
        // ospark-check looks for these words, or it would take the line for one about an application.
        #expect(report.lines[0].contains("macOS did not answer"))
    }

    @Test func c6_resizesNothingForADisplayThatIsGone() throws {
        let mac = FakeMac(behaviors: [1: .refusesUntilItFits])
        let large = rect(5051, 0, 4000, 1000)
        mac.add(notes, large)
        mac.afterFirstMove { $0.changeDisplays() }
        let report = try gather(on: mac)
        #expect(mac.requests == [.position(0, CGPoint(x: 0, y: 30))] && mac.frames == [large])
        #expect(report.status == 1 && report.lines[0].hasPrefix("The displays changed during this run"))
    }

    @Test func c6_remembersThatTheDisplaysChanged() throws {
        let mac = FakeMac()
        mac.add(notes, lost)
        mac.add(safari, lost)
        mac.beforeMoving { $0.changeDisplaysForAMoment() }
        let report = try gather(on: mac)
        #expect(mac.requests.isEmpty)
        #expect(report.status == 1 && report.lines[0].hasPrefix("The displays changed during this run"))
    }

    /// Also with nothing to move, because the windows were compared with the old displays.
    @Test func c13_doesNotTrustOldDisplays() throws {
        let mac = FakeMac()
        mac.add(notes, inView)
        mac.changeDisplays()
        for arguments in [[], ["--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1 && !report.text.contains("No window is out of reach."))
        }
    }

    @Test(arguments: [[], ["--dry-run"], ["--all"]]) func c13_namesALostDialog(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, lost, kind: .other)
        mac.add(safari, lost, kind: .other)
        mac.add(safari, rect(5051, 900, 400, 300), kind: .other)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: [
            "Notes has 1 dialog or panel out of reach. This command does not move dialogs or panels.",
            "Safari has 2 dialogs or panels out of reach. This command does not move dialogs or panels.",
        ]))
        #expect(mac.requests.isEmpty)
    }

    @Test(arguments: [true, false]) func c13_namesALostDialogBesideAWindow(dialogIsInFront: Bool) throws {
        let mac = FakeMac()
        if dialogIsInFront { mac.add(notes, lost, kind: .other) }
        mac.add(notes, lost)
        if !dialogIsInFront { mac.add(notes, lost, kind: .other) }
        let report = try gather(on: mac)
        #expect(report.status == 1)
        #expect(report.lines.starts(with: ["Moved 1 window to the main display:", "  Notes: 1"]))
        #expect(report.text.contains("Notes has 1 dialog or panel out of reach."))
    }

    @Test func c13_aWindowThatClosesIsNoFailure() throws {
        let mac = FakeMac(behaviors: [1: .closesWhenMoved])
        mac.add(notes, lost, listed: false)
        #expect(try gather(on: mac).status == 0)
    }

    @Test func c13_permissionComesBeforeEverythingElse() throws {
        let mac = FakeMac(behaviors: [1: .frozen], isTrusted: false)
        #expect(try gather(["--dry-run"], on: mac).status == 2)
    }

    /// No type in the libraries can hold a title, so the check is that the code never asks for one or saves anything.
    @Test func c14_neverReadsATitleOrWritesAnotherFile() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources")
        let forbidden = [
            "kAXTitle", "AXTitle", "kCGWindowName", "kAXDocument", "AXDocument", "kAXValueAttribute",
            "kAXDescription", "FileManager", "FileHandle", "UserDefaults", "write(to", "fopen", "NSLog", "Logger",
            "print(", "O_CREAT", "O_WRONLY", "O_RDWR", "rename(", "renamex_np(", "renameatx_np(", "mkdir(", ".write(", "createDirectory",
        ]
        // The saved positions, for parktest restore, and the logs. The lock file stays empty.
        let mayWrite = [
            "SavedFolder.swift": ["O_CREAT", "O_WRONLY", "rename(", "renamex_np(", "mkdir(", ".write("],
            "FileLock.swift": ["O_CREAT", "O_RDWR"],
            // It only passes the text on to LogFile.
            "RunLog.swift": [".write("],
            "LogFile.swift": ["O_CREAT", "O_WRONLY"],
            "LogFolder.swift": ["mkdir(", "FileHandle"],
        ]
        // These save nothing. The first two delete what Test Reopener saved, and check that it is gone.
        let harmless = [
            "UserDefaults.standard.removePersistentDomain(forName: domain)",
            "UserDefaults.standard.persistentDomain(forName: domain)", "FileHandle.nullDevice",
        ]
        var files = 0
        for folder in ["OmniSpaceParkCore", "OmniSpaceParkMac", "gather-windows", "parktest"] {
            let names = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: folder).path)
            for name in names where name.hasSuffix(".swift") {
                files += 1
                var code = try String(contentsOf: root.appending(path: "\(folder)/\(name)"), encoding: .utf8)
                for phrase in harmless { code = code.replacingOccurrences(of: phrase, with: "") }
                for word in forbidden where mayWrite[name]?.contains(word) != true { #expect(!code.contains(word), "\(name) contains \(word)") }
            }
        }
        #expect(files >= 10)
    }

    @Test(arguments: [[], ["--dry-run"]], [true, false])
    func c15_namesAWindowThatIsNotReported(arguments: [String], isInFront: Bool) throws {
        for givesNumbers in [true, false] {
            let mac = FakeMac(givesNumbers: givesNumbers)
            // Parked at the same place as a window that is reported.
            if isInFront { mac.add(notes, lost, reported: false) }
            mac.add(notes, lost)
            if !isInFront { mac.add(notes, lost, reported: false) }
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.contains(
                "Notes does not report 1 window out of reach, so this command cannot move it. "
                    + "Quit Notes and open it again."))
            #expect(mac.frames[isInFront ? 0 : 1] == lost)
        }
    }

    /// Two windows at the same place, and only the first one is reported. It needs no rescue any more.
    @Test func c15_aWindowThatIsBackDoesNotHideAnotherOne() throws {
        let changes: [@Sendable (inout FakeMac.Window) -> Void] = [
            { $0.frame = inView }, { $0.isClosed = true }, { $0.kind = .minimized },
        ]
        for (change, givesNumbers) in changes.flatMap({ [($0, true), ($0, false)] }) {
            let mac = FakeMac(givesNumbers: givesNumbers)
            mac.add(notes, lost)
            mac.add(notes, lost, reported: false)
            mac.beforeMoving { $0.change(0, change) }
            let report = try gather(on: mac)
            #expect(report.status == 1 && mac.requests.isEmpty)
            #expect(report.lines[0].hasPrefix("Notes does not report 1 window out of reach"), "\(report.text)")
        }
    }

    /// The first one has just 100 points in view, and the second one only 99.
    @Test(arguments: [[], ["--dry-run"]], [true, false])
    func c15_aWindowInReachDoesNotHideTheOneBesideIt(arguments: [String], isInFront: Bool) throws {
        let mac = FakeMac(displays: [center])
        if isInFront { mac.add(notes, rect(3261, 500, 800, 600), reported: false) }
        mac.add(notes, rect(3260, 500, 800, 600))
        if !isInFront { mac.add(notes, rect(3261, 500, 800, 600), reported: false) }
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1 && mac.requests.isEmpty)
        #expect(report.lines[0].hasPrefix("Notes does not report 1 window out of reach"), "\(report.text)")
    }

    /// The owner or an application did this while another window was rescued.
    @Test func c13_namesAWindowThatWasLostDuringTheRun() throws {
        let mail = app(3, "Mail", hidden: true)
        let away = rect(9000, 0, 800, 600)
        // Nothing else shows that these are open now.
        let cases: [(add: (FakeMac) -> Void, change: @Sendable (FakeMac) -> Void, name: String)] = [
            ({ $0.add(notes, lost, kind: .minimized) }, { $0.change(1) { $0.kind = .ordinary } }, "Notes"),
            ({ $0.add(notes, away, kind: .minimized, offScreen: .tab) },
                { $0.change(1) { ($0.kind, $0.offScreen) = (.ordinary, .outsideEveryDisplay) } }, "Notes"),
            ({ $0.add(notes, inView) }, { $0.change(1) { $0.frame = lost } }, "Notes"),
            ({ $0.add(notes, lost, reported: false, listed: false) }, { $0.change(1) { $0.isListed = true } }, "Notes"),
            ({ $0.add(mail, lost) }, { $0.show(mail) }, "Mail"),
        ]
        for (index, (add, change, name)) in cases.enumerated() {
            let mac = FakeMac(applications: [notes, safari, mail])
            mac.add(safari, lost)
            add(mac)
            mac.afterFirstMove(change)
            let report = try gather(on: mac)
            #expect(report.status == 1, "\(index)")
            #expect(report.lines.starts(with: [
                "Moved 1 window to the main display:", "  Safari: 1",
                "\(name) has 1 window that went out of reach during this run. Run this again.",
            ]), "\(index): \(report.text)")
        }
    }

    @Test func c13_namesADialogThatWasLostDuringTheRun() throws {
        let mac = FakeMac()
        mac.add(safari, lost)
        mac.add(notes, inView, kind: .other)
        mac.afterFirstMove { $0.change(1) { $0.frame = lost } }
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("Notes has 1 dialog or panel out of reach."))
    }

    @Test func c13_namesASilentHelperWhoseWindowWasLostDuringTheRun() throws {
        let helper = app(4, "Helper", background: true)
        let mac = FakeMac(applications: [safari, helper], behaviors: [4: .frozen])
        mac.add(safari, lost)
        mac.add(helper, lost, listed: false)
        mac.afterFirstMove { $0.change(1) { $0.isListed = true } }
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("Helper did not answer"), "\(report.text)")
    }

    /// The size is corrected at the last look, and the application undoes that too.
    @Test func c13_aCorrectionThatIsUndoneIsNoSuccess() throws {
        let mac = FakeMac(behaviors: [1: .growsBackLater])
        let large = rect(0, 30, 4000, 600)
        mac.add(notes, large)
        var limits = Limits(Settings())
        limits.settle = .milliseconds(60)
        let report = try gather(["--all"], on: mac, limits: limits)
        #expect(report.status == 1 && mac.frames == [large])
        #expect(report.lines.starts(with: ["Could not move 1 window:", "  Notes: 1"]), "\(report.text)")
        // It does not fight the application.
        #expect(mac.requests.filter { if case .size = $0 { true } else { false } }.count == 2)
    }

    /// macOS has such a window, but does not list it as on the screen.
    @Test(arguments: [[], ["--dry-run"]]) func c15_namesAWindowWhollyOutsideEveryDisplay(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .outsideEveryDisplay)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1)
        #expect(report.lines[0].hasPrefix("Notes does not report 1 window out of reach"))
    }

    @Test func c1_bringsBackAWindowWhollyOutsideEveryDisplay() throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), offScreen: .outsideEveryDisplay)
        #expect(try gather(on: mac).status == 0)
        #expect(mac.frames == [rect(0, 30, 800, 600)])
    }

    /// Only 10 points of it are in view.
    @Test func c15_namesALowWindow() throws {
        let mac = FakeMac()
        mac.add(notes, rect(5042, 200, 500, 40), reported: false)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.lines[0].hasPrefix("Notes does not report 1 window out of reach"))
    }

    @Test func c15_doesNotSayToQuitBecauseOfASheet() throws {
        let sheet = rect(5201, 250, 500, 300)
        let advice = "Notes has 1 more window out of reach. It may be a sheet, which follows its window. "
            + "If it does not come back with the others, quit Notes and open it again."
        for (arguments, behavior) in [(["--dry-run"], FakeMac.Behavior.normal), ([], .ignoresMoves)] {
            let mac = FakeMac(behaviors: [1: behavior])
            mac.add(notes, sheet, reported: false)
            mac.add(notes, lost)
            let report = try gather(arguments, on: mac)
            #expect(report.status == 1)
            #expect(report.lines.contains(advice))
            #expect(!report.text.contains("does not report"))
        }
        // The window was moved and this one did not follow, so it is no sheet.
        let mac = FakeMac()
        mac.add(notes, sheet, reported: false)
        mac.add(notes, lost)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("Notes does not report 1 window out of reach"))
    }

    @Test func c15_raisesNoFalseAlarm() throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, safari, mail])
        // Dialogs and panels that are in view, transparent, tiny or not on the screen.
        mac.add(notes, inView, kind: .other)
        mac.add(notes, lost, kind: .other, alpha: 0)
        mac.add(notes, rect(9000, 0, 1, 1), kind: .other)
        mac.add(notes, rect(7000, 0, 500, 400), kind: .other, listed: false)
        mac.add(notes, inView, reported: false)
        // Wholly on a display, but mostly under the menu bar.
        mac.add(notes, rect(500, 0, 400, 60), reported: false)
        mac.add(notes, lost, reported: false, alpha: 0)
        mac.add(notes, lost, reported: false, layer: 25)
        mac.add(notes, rect(9000, 0, 1, 1), reported: false)
        mac.add(notes, rect(9000, 0, 500, 10), reported: false)
        // macOS has these too, but they are not open here.
        mac.add(notes, lost, reported: false, offScreen: .tab)
        mac.add(notes, lost, reported: false, offScreen: .otherSpace)
        mac.add(notes, rect(9000, 0, 1, 1), reported: false, offScreen: .outsideEveryDisplay)
        // In no list.
        mac.add(notes, lost, reported: false, listed: false)
        // Belongs to a program that is not an application.
        mac.add(app(77, "Agent"), lost, reported: false)
        // Gone at the second look.
        mac.add(notes, lost, reported: false, goesAway: true)
        mac.add(mail, lost, reported: false)
        for arguments in [[], ["--dry-run"]] {
            let report = try gather(arguments, on: mac)
            #expect(report.status == 0, "\(report.text)")
            #expect(report.lines[0] == "No window is out of reach.")
        }
    }

    @Test func c15_saysWhenThereIsNoWindowList() throws {
        for mac in [FakeMac(givesList: false), FakeMac(givesOffScreenList: false)] {
            let report = try gather(on: mac)
            #expect(report.status == 1 && report.text.contains("macOS gave no complete window list"))
        }
    }

    @Test(arguments: [[], ["--dry-run"]]) func c15_saysWhenMacOSRefusesToSayIfAWindowIsOpen(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refused)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1 && report.text.contains("macOS gave no complete window list"))
        #expect(!report.text.contains("No window is out of reach."))
    }

    @Test func c15_aRefusalDoesNotHideTheOtherWindows() throws {
        let helper = app(4, "Helper", background: true)
        let mac = FakeMac(applications: [notes, safari, helper], behaviors: [helper.pid: .frozen])
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refused)
        mac.add(safari, rect(9000, 0, 800, 600), reported: false, offScreen: .outsideEveryDisplay)
        let report = try gather(on: mac)
        #expect(report.status == 1 && report.text.contains("macOS gave no complete window list"))
        #expect(report.text.contains("Safari does not report 1 window out of reach"), "\(report.text)")
        #expect(!report.text.contains("Helper"), "\(report.text)")
    }

    @Test(arguments: [[], ["--dry-run"]]) func c15_askingAgainKeepsWhatWasFound(arguments: [String]) throws {
        let mac = FakeMac()
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refusedAndGone)
        mac.add(safari, rect(9000, 0, 800, 600), reported: false, offScreen: .openThenRefused)
        let report = try gather(arguments, on: mac)
        #expect(report.status == 1)
        #expect(report.text.contains("Safari does not report 1 window out of reach"), "\(report.text)")
    }

    /// Part of the window is in view, so the public list has it.
    @Test func c15_namesAWindowWithoutThePrivateList() throws {
        for mac in [FakeMac(givesOffScreenList: false), FakeMac(offScreenListTakes: 3)] {
            mac.add(notes, lost, reported: false)
            let report = try gather(on: mac, limits: short)
            #expect(report.status == 1 && report.text.contains("macOS gave no complete window list"))
            #expect(report.text.contains("Notes does not report 1 window out of reach"), "\(report.text)")
        }
    }

    @Test func c15_raisesNoAlarmForARefusalThatDoesNotMatter() throws {
        let mail = app(3, "Mail", hidden: true)
        let mac = FakeMac(applications: [notes, safari, mail])
        mac.add(notes, rect(9000, 0, 800, 600), reported: false, offScreen: .refusedAndGone)
        mac.add(notes, inView, reported: false, offScreen: .refused)
        mac.add(notes, rect(9000, 0, 1, 1), reported: false, offScreen: .refused)
        mac.add(mail, lost, reported: false, offScreen: .refused)
        mac.add(app(77, "Agent"), lost, reported: false, offScreen: .refused)
        let report = try gather(on: mac)
        #expect(report.status == 0 && report.lines[0] == "No window is out of reach.", "\(report.text)")
    }

    private var short: Limits {
        var limits = Limits(Settings())
        limits.reading = .milliseconds(500)
        limits.moving = .milliseconds(1000)
        limits.whole = .milliseconds(1100)
        limits.settle = .zero
        return limits
    }
}
