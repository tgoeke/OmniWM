import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import TestAppCore
import Testing

@testable import OmniSpaceParkCore

/// Trials in which each kind of waiting lasts long enough to be interrupted.
enum Course: CaseIterable {
    case fight, windowStaysHidden, reopen, doesNotQuit, doesNotReopen

    var command: ParkingCommand {
        switch self {
        case .fight, .windowStaysHidden: .fightsBack(putBack: false)
        default: .reopens(putBack: false)
        }
    }
}

/// The numbers are those of the acceptance criteria in story S1.05. No application is started.
@MainActor
@Suite struct TestAppTrialTests {
    private let mac = FakeParkingMac()
    /// Below the menu bar of the parking display.
    private let hidden = CGPoint(x: 5052, y: 1959)
    private let middle = rect(1440, 800, 480, 320)

    init() {
        mac.add(1, notes, rect(-2000, 0, 800, 600))
        mac.add(3, safari, rect(3500, 200, 900, 700))
    }

    /// Every run must leave the owner's windows alone, and close the test application and forget
    /// its position before the display goes away.
    private func run(_ command: ParkingCommand) throws -> ParkingReport {
        let report = try #require(ParkingTest(command, on: mac, settings: Settings())).run()
        #expect(mac.creations <= 1)
        #expect(mac.actions.count { $0 == .remove } == mac.creations)
        #expect(mac.movedWindows.isSubset(of: [701]))
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600) && mac.frame(of: 3) == rect(3500, 200, 900, 700))
        #expect(!mac.actions.contains { if case .size = $0 { true } else { false } })
        if mac.canBeKilled { #expect(mac.testApp == nil || mac.testApp?.end != nil) }
        if case .reopens = command, mac.starts > 0 {
            #expect(mac.actions.first == .forget)
            let end = try #require(mac.actions.lastIndex(of: .forget))
            for kind in [FakeParkingMac.Action.killApp, .startApp(.reopener), .quitApp] {
                #expect(mac.actions.lastIndex(of: kind) ?? 0 < end)
            }
            if mac.canForget { #expect(mac.savedPosition == nil) }
        }
        if case .fightsBack = command { #expect(!mac.actions.contains(.forget)) }
        if let removal = mac.actions.firstIndex(of: .remove) {
            #expect(mac.actions[removal...].allSatisfy {
                switch $0 {
                case .remove, .origins, .closeWindows: true
                default: false
                }
            })
        }
        return report
    }

    private func fight(putBack: Bool = false) throws -> ParkingReport { try run(.fightsBack(putBack: putBack)) }
    private func reopen(putBack: Bool = false) throws -> ParkingReport { try run(.reopens(putBack: putBack)) }

    private var moves: Int { mac.actions.count { if case .position = $0 { true } else { false } } }

    // MARK: 1 and 2

    @Test func c1_movesTheWindowTenTimesAndStops() throws {
        let report = try fight()
        #expect(report.status == 0)
        #expect(moves == 10)
        #expect(mac.actions.contains(.position(701, hidden)))
        #expect(mac.actions.filter { $0 == .startApp(.fighter) }.count == 1)
        #expect(mac.now < .seconds(15))
        #expect(report.lines.contains("  parktest: asked for 10 moves, 10 arrived, 0 did not arrive in time"))
        #expect(report.lines.contains(
            "  Test Fighter: moved its window back 10 times as measured by parktest, 10 times by its own count"))
        #expect(report.lines.contains("  Move 1: arrived after 0.00 seconds, moved back 0.16 seconds later"))
        #expect(report.lines.contains("  Move 10: arrived after 0.00 seconds, moved back 0.16 seconds later"))
        #expect(report.lines.contains { $0.hasPrefix("  The fight ended after 10 moves, in 1.") })
        #expect(report.lines.contains("  On the physical display PA32QCV, at (1440, 800), 480 x 320 points"))
        #expect(report.text.contains("All physical displays are the same as at the start"))
    }

    @Test func c1_stopsAfterTenSeconds() throws {
        mac.fighterPause = .milliseconds(1500)
        let report = try fight()
        #expect(report.status == 0)
        #expect(moves == 7)
        #expect(report.lines.contains("  The fight ended at the time limit, after 10.0 seconds."))
        #expect(report.text.contains("  Move 7: arrived after 0.00 seconds, not moved back before the fight ended"))
        #expect(report.lines.contains("  On the parking display, at (5052, 1959), 480 x 320 points"))
    }

    @Test func c1_doesNotMoveAWindowThatStaysHidden() throws {
        mac.fighterFightsBack = false
        let report = try fight()
        #expect(report.status == 0 && moves == 1)
        #expect(report.lines.contains(
            "  Test Fighter: moved its window back 0 times as measured by parktest, 0 times by its own count"))
        #expect(report.lines.contains("  parktest: asked for 1 move, 1 arrived, 0 did not arrive in time"))
    }

    @Test func c2_countsARefusedMove() throws {
        var attempt = 0
        mac.onMove = { [mac, middle] number in
            attempt += 1
            if attempt == 2 { mac.windowsByNumber[number]?.frame = middle }
        }
        let report = try fight()
        #expect(report.status == 0 && moves == 10)
        #expect(report.lines.contains("  parktest: asked for 10 moves, 9 arrived, 1 did not arrive in time"))
        #expect(report.lines.contains("  Move 2: did not arrive in time. macOS or the application refused it, or it came later"))
        #expect(report.text.contains("back 9 times as measured by parktest, 9 times by its own count"))
    }

    /// The application carries out the first move just after the time for it. Nothing shows which request
    /// moved the window then, so the report must not say that macOS refused one.
    @Test func c2_doesNotTakeALateMoveForARefusedOne() throws {
        mac.ignoresMoves = [701]
        var isFirst = true
        mac.onMove = { [mac, hidden] _ in
            guard isFirst else { return }
            isFirst = false
            mac.after(.milliseconds(1050)) {
                mac.windowsByNumber[701]?.frame.origin = hidden
                mac.ignoresMoves = []
            }
        }
        let report = try fight()
        #expect(report.lines.contains(
            "  Move 1: did not arrive in time. macOS or the application refused it, or it came later"))
        #expect(report.lines.contains { $0.hasPrefix("  Move 2: arrived after ") && $0.contains("This can be an earlier move, arriving late") })
        #expect(!report.text.contains("refused by macOS"))
    }

    /// The second request can arrive during the third move, and so on.
    @Test func c2_everyMoveAfterAMissedOneIsUncertain() {
        var fight = Fight(start: .zero, mostMoves: 10, longest: .seconds(10), countAtStart: 0, target: hidden)
        let away = CGRect(origin: hidden, size: middle.size)
        func look(_ frame: CGRect, _ milliseconds: Int) -> Bool {
            fight.isOver(at: frame, count: 0, now: .milliseconds(milliseconds), arriving: .seconds(1))
        }
        fight.begin(from: middle, count: 0, at: .zero)
        #expect(look(middle, 1000))
        for start in [1000, 1200] {
            fight.begin(from: middle, count: 0, at: .milliseconds(start))
            #expect(!look(away, start + 50))
            #expect(look(middle, start + 200))
        }
        #expect(fight.moves.map(\.mayBeEarlier) == [false, true, true])
    }

    /// macOS lists no displays just before the first move, until the time of the fight is over.
    @Test func c1_startsNoMoveAfterTheTimeLimit() throws {
        mac.onSay = { [mac] text in
            guard text.hasPrefix("Moving the test window") else { return }
            mac.cannotListDisplays = true
            mac.after(.seconds(3)) { mac.cannotListDisplays = false }
        }
        let settings = try Settings(json: Data(#"{ "parking.fightTime": 2 }"#.utf8))
        let report = try #require(ParkingTest(.fightsBack(putBack: false), on: mac, settings: settings)).run()
        #expect(moves == 0 && report.lines.contains("  The fight ended at the time limit, after 3.0 seconds."))
        #expect(report.status == 2 && report.text.contains("Nothing was measured"))
    }

    /// The fight is over, and then macOS gives no place for the window.
    @Test func c2_anUnknownEndIsNoSuccess() throws {
        let count = Settings().count(.parkingFightMoves)
        mac.onMove = { [mac] _ in
            guard moves == count else { return }
            mac.after(mac.fighterPause + .milliseconds(100)) { mac.withoutPlace = [701] }
        }
        let report = try fight()
        #expect(report.lines.contains("  The fight ended after 10 moves, in 1.6 seconds."))
        #expect(report.lines.contains("  It was closed, or macOS did not say where it was."))
        #expect(report.status == 2)
    }

    @Test func c2_stopsAtTheTimeLimitIfEveryMoveIsRefused() throws {
        mac.ignoresMoves = [701]
        let report = try fight()
        #expect((9...10).contains(moves))
        #expect(report.text.contains(" 0 arrived, "))
        #expect(mac.now < .seconds(17))
    }

    @Test func c2_tellsAnUndoneMoveFromARefusedOne() throws {
        mac.fighterPause = .zero
        let report = try fight()
        #expect(report.lines.contains("  parktest: asked for 10 moves, 10 arrived, 0 did not arrive in time"))
        #expect(report.lines.contains("  Move 1: undone before parktest could measure it"))
        #expect(report.text.contains("back 10 times as measured by parktest, 10 times by its own count"))
    }

    @Test func c2_saysIfMacOSChoosesAnotherPlace() throws {
        mac.onMove = { [mac] in mac.windowsByNumber[$0]?.frame.origin.x += 40 }
        #expect(try fight().text.contains(
            "arrived after 0.00 seconds, but macOS put it at (5092, 1959), 480 x 320 points, moved back"))
    }

    @Test func c2_countsAReturnToAnotherPlace() throws {
        mac.fighterMiss = 40
        let report = try fight()
        #expect(moves == 10)
        #expect(report.text.contains("back 10 times as measured by parktest, 10 times by its own count"))
        #expect(report.lines.contains("  On the physical display PA32QCV, at (1840, 800), 480 x 320 points"))
    }

    /// The number that Test Fighter prints can arrive after its window.
    @Test func c2_aLateNumberDoesNotHideARefusedMove() {
        var fight = Fight(start: .zero, mostMoves: 10, longest: .seconds(10), countAtStart: 3, target: hidden)
        let away = CGRect(origin: hidden, size: middle.size)
        func look(_ frame: CGRect, _ count: Int, _ milliseconds: Int) -> Bool {
            fight.isOver(at: frame, count: count, now: .milliseconds(milliseconds), arriving: .seconds(1))
        }
        fight.begin(from: middle, count: 3, at: .zero)
        #expect(!look(away, 3, 20))
        #expect(look(middle, 3, 200))
        fight.begin(from: middle, count: 3, at: .milliseconds(200))
        #expect(!look(middle, 4, 220))
        #expect(look(middle, 4, 1200))
        #expect(fight.moves[1].wasMissed)
        #expect(fight.returns == 1 && fight.arrived == 1 && fight.missed == 1)
    }

    @Test func c2_theFightHasTwoLimits() {
        var fight = Fight(start: .seconds(5), mostMoves: 2, longest: .seconds(10), countAtStart: 0, target: hidden)
        #expect(fight.mayMove(at: .milliseconds(14_999)))
        #expect(!fight.mayMove(at: .seconds(15)))
        fight.begin(from: middle, count: 0, at: .seconds(5))
        #expect(fight.mayMove(at: .seconds(6)))
        fight.begin(from: middle, count: 0, at: .seconds(6))
        #expect(!fight.mayMove(at: .seconds(7)))
    }

    @Test func readsOnlyCompleteLines() {
        var status = TestAppStatus(pid: 1, output: "opened pid=1 window=70")
        #expect(status.window == nil)
        status.output = "opened pid=1 window=701 frame=1,2,3,4 state=normal\nmoved back 9\nmoved back 1"
        #expect(status.window == 701 && status.returns == 9)
    }

    // MARK: 3 and 4

    @Test func c3_quitsWhileHiddenAndOpensAgainOnTheParkingDisplay() throws {
        let report = try reopen()
        #expect(report.status == 0)
        #expect(mac.actions == [
            .forget, .startApp(.reopener), .create, .origins([FakeParkingMac.parkingID: parkingCorner]),
            .position(701, hidden), .quitApp, .startApp(.reopener), .killApp, .forget, .remove, .closeWindows,
        ])
        #expect(report.lines.contains { $0.hasPrefix("  yes, after 0.1 seconds. Its window was on the parking display, at (5052, 1959)") })
        #expect(report.lines.contains("  On the parking display, at (5052, 1959), 480 x 320 points"))
        #expect(report.lines.contains("  This is where it was when the application quit."))
        #expect(report.lines.contains("  No part of it was on a physical display, measured for 1.5 seconds."))
    }

    @Test func c4_saysIfMacOSMovesTheWindowToAPhysicalDisplay() throws {
        mac.restoring = { _ in rect(3400, 100, 480, 320) }
        let report = try reopen()
        #expect(report.status == 0)
        #expect(report.lines.contains("  On the physical display LG Ultra HD, at (3400, 100), 480 x 320 points"))
        #expect(report.text.contains("This is NOT where it was"))
        #expect(report.lines.contains("  A part of it could be seen on LG Ultra HD, measured for 1.5 seconds."))
    }

    @Test func c4_noticesASmallPartInView() throws {
        mac.restoring = { $0.offsetBy(dx: -20, dy: -60) }
        let report = try reopen()
        #expect(report.text.contains("  On the parking display, at (5032, 1899)"))
        #expect(report.text.contains("A part of it could be seen on LG Ultra HD"))
    }

    /// The application reports its window only after a while.
    @Test func c4_noticesAWindowInViewBeforeItIsReported() throws {
        mac.showsFirstAt = [2: middle]
        let report = try reopen()
        #expect(report.status == 0)
        #expect(report.lines.contains("  At first on the physical display PA32QCV, at (1440, 800), 480 x 320 points"))
        #expect(report.lines.contains("  Then on the parking display, at (5052, 1959), 480 x 320 points"))
        #expect(report.lines.contains("  A part of it could be seen on PA32QCV, measured for 1.5 seconds."))
        #expect(!report.text.contains("NOT measured"))
    }

    @Test func c4_saysIfTheFirstMomentsWereNotMeasured() throws {
        mac.listsWindowEarly = false
        let report = try reopen()
        #expect(report.lines.contains("  No part of it was on a physical display, measured for 1.0 seconds."))
        #expect(report.lines.contains("  The time before the application reported its window was NOT measured."))
    }

    @Test func c4_saysIfTheWindowIsOnNoDisplay() throws {
        mac.restoring = { _ in rect(-9000, 0, 480, 320) }
        #expect(try reopen().text.contains("  On no display, at (-9000, 0)"))
    }

    /// The display with our numbers is the parking display, wherever a physical one is.
    @Test func c4_tellsDisplaysApartByTheirIdentity() {
        let place = CGRect(origin: parkingCorner, size: ParkingDisplay.size)
        let window = CGRect(origin: hidden, size: middle.size)
        var reopening = Reopening()
        reopening.note(window, on: deskDisplays + [display(8, "Impostor", place)], at: .zero, isReported: true)
        #expect(reopening.first?.display?.name == "Impostor" && reopening.seenOn == ["Impostor"])
    }

    @Test func c4_saysIfNoPositionWasSaved() throws {
        mac.savesPosition = false
        #expect(try reopen().text.contains("The application found no saved position"))
    }

    @Test func c3_doesNotQuitAWindowThatIsNotHidden() throws {
        mac.ignoresMoves = [701]
        let report = try reopen()
        #expect(report.status == 2 && report.lines[0].contains("could not be hidden"))
        #expect(!mac.actions.contains(.quitApp))
        #expect(report.lines.contains(
            "  not tested, the window could not be hidden. Its window was on the physical display PA32QCV, "
                + "at (1440, 800), 480 x 320 points"))
    }

    @Test func c3_aWindowBeyondEveryDisplayIsNotHidden() throws {
        mac.onMove = { [mac] in mac.windowsByNumber[$0]?.frame.origin = CGPoint(x: -9000, y: 0) }
        let report = try reopen()
        #expect(report.status == 2 && report.lines[0].contains("could not be hidden"))
        #expect(!mac.actions.contains(.quitApp))
        #expect(report.text.contains("could not be hidden. Its window was on no display, at (-9000, 0)"))
    }

    /// The window is hidden by the first moment, and the application is asked to quit before the last.
    @Test(arguments: [
        (2900, "not tested, the trial was stopped first"), (3300, "not tested, the trial was stopped first"),
        (3700, "not known, the trial was stopped while parktest waited for it to quit"),
    ])
    func c4_saysHowFarTheTrialCame(_ milliseconds: Int, _ answer: String) throws {
        mac.at(.milliseconds(milliseconds)) { [mac] in mac.stopWasRequested = true }
        let report = try reopen()
        #expect(mac.actions.contains(.quitApp) == (milliseconds == 3700))
        #expect(report.text.contains("  \(answer). Its window was on the parking display, at (5052, 1959)"))
    }

    // MARK: 5

    /// The window that the application names must be its own.
    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func c5_neverMovesAWindowOfAnotherApplication(_ command: ParkingCommand) throws {
        mac.add(5, notes, middle)
        mac.reportedWindow = 5
        let report = try run(command)
        #expect(report.status == 2 && report.lines[0].contains("did not open its window"))
        #expect(mac.creations == 0 && mac.movedWindows.isEmpty)
    }

    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func c5_stopsIfTheWindowOpensElsewhere(_ command: ParkingCommand) throws {
        mac.opensAt = rect(3400, 100, 480, 320)
        let report = try run(command)
        #expect(report.status == 2 && report.lines[0] == "macOS did not open a test window on PA32QCV.")
        #expect(mac.creations == 0 && mac.movedWindows.isEmpty)
    }

    // MARK: Applications that misbehave

    @Test func c6_doesNotWaitForeverForAnApplicationThatDoesNotQuit() throws {
        mac.quitEnd = nil
        let report = try reopen()
        #expect(report.status == 2)
        #expect(report.lines[0] == "Omnipark Test Reopener did not quit normally, so the test stopped.")
        #expect(report.text.contains("  no, it did not quit normally. Its window was on the parking display"))
        #expect(mac.now < .seconds(20) && mac.starts == 1 && mac.actions.contains(.killApp))
    }

    @Test func c6_aCrashIsNotANormalQuit() throws {
        mac.quitEnd = .other
        let report = try reopen()
        #expect(report.lines[0].contains("did not quit normally"))
        #expect(report.text.contains("  no, it did not quit normally. Its window was"))
    }

    @Test func c6_doesNotWaitForeverForAnApplicationThatDoesNotReopen() throws {
        mac.opensNothing = [2]
        let report = try reopen()
        #expect(report.status == 2)
        #expect(report.lines[0] == "Omnipark Test Reopener did not open again, so the test stopped.")
        #expect(mac.now < .seconds(25))
    }

    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func c6_createsNoDisplayIfTheWindowDoesNotOpen(_ command: ParkingCommand) throws {
        mac.opensNothing = [1]
        let report = try run(command)
        #expect(report.status == 2 && report.lines[0].contains("did not open its window"))
        #expect(mac.creations == 0)
    }

    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func c6_stopsIfTheApplicationDoesNotAnswer(_ command: ParkingCommand) throws {
        mac.at(.seconds(2)) { [mac] in mac.frozenUntil = [901: .seconds(1000)] }
        let report = try run(command)
        #expect(report.status == 2 && report.lines[0].contains("did not answer"))
        #expect(mac.now < .seconds(15))
    }

    @Test func c6_stopsIfTheWindowIsClosed() throws {
        mac.at(.milliseconds(3000)) { [mac] in mac.endTestApp(.normal) }
        let report = try fight()
        #expect(report.lines[0] == "The window of Omnipark Test Fighter was closed, so the test stopped.")
        #expect(report.lines.contains("  It was closed, or macOS did not say where it was."))
        #expect(!mac.actions.contains(.killApp))
    }

    @Test func c6_saysIfTheApplicationCannotBeClosed() throws {
        mac.canBeKilled = false
        let report = try fight()
        #expect(report.status == 1)
        #expect(report.lines[0] == "Omnipark Test Fighter is still running. Force-quit it.")
    }

    /// Its window may still be hidden.
    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func c6_keepsThePositionsWhileTheApplicationMayBeOpen(_ command: ParkingCommand) throws {
        (mac.canBeKilled, mac.quitEnd, mac.canDelete) = (false, nil, false)
        let report = try run(command)
        #expect(report.status != 0 && report.lines.contains(.testWindowOpen), "\(report.text)")
        #expect(mac.saved.flatMap(SavedWindows.init)?.windows.count == 1 && !report.text.contains("Delete"))
        let later = ParkingRestore(on: mac, settings: SettingsFile(path: "/no/such/file")).run()
        #expect(later.status == 2 && later.lines.contains(.testWindowOpen) && mac.saved != nil, "\(later.text)")
        mac.endTestApp(.normal)
        mac.canDelete = true
        #expect(ParkingRestore(on: mac, settings: SettingsFile(path: "/no/such/file")).run().status == 0 && mac.saved == nil)
    }

    /// The first one has quit, and only that one is in the file.
    @Test func c6_keepsThePositionsWhileTheReopenedApplicationMayBeOpen() throws {
        (mac.canBeKilled, mac.canDelete) = (false, false)
        let report = try reopen()
        #expect(report.status != 0 && report.lines.contains(.testWindowOpen), "\(report.text)")
        #expect(mac.starts == 2 && mac.windowsByNumber[701] == nil && mac.windowsByNumber[702] != nil)
        let reopener = TestAppKind.reopener
        mac.applications.append(app(902, reopener.name, id: reopener.bundleID))
        func restore() -> ParkingReport { ParkingRestore(on: mac, settings: SettingsFile(path: "/no/such/file")).run() }
        for _ in 1...2 {
            let later = restore()
            #expect(later.status == 2 && later.lines.contains(.testWindowOpen) && mac.saved != nil, "\(later.text)")
        }
        let test = try #require(ParkingTest(.own(putBack: false), on: mac, settings: Settings())).run()
        #expect(test.isRefusal && test.lines.contains(.testWindowOpen) && mac.saved != nil, "\(test.text)")
        mac.endTestApp(.normal)
        mac.applications.removeLast()
        mac.canDelete = true
        #expect(restore().status == 0 && mac.saved == nil)
    }

    @Test func c6_saysIfThePositionCannotBeDeleted() throws {
        mac.canForget = false
        let report = try reopen()
        #expect(report.status == 1)
        #expect(report.lines[0].contains("defaults delete io.github.tgoeke.omnipark.test-reopener \"NSWindow Frame OmniparkTestReopener\""))
    }

    @Test func c6_startsNothingIfAnOldPositionStays() throws {
        mac.savedPosition = middle
        mac.canForget = false
        #expect(try reopen().isRefusal)
        #expect(mac.actions == [.forget])
    }

    @Test func c3_forgetsAnOldPositionFirst() throws {
        mac.savedPosition = rect(3400, 100, 480, 320)
        #expect(try reopen().status == 0)
    }

    // MARK: 6

    /// Something happens at a moment, and the clean-up must begin soon after it.
    private func interrupt(_ course: Course, at milliseconds: Int, _ event: @escaping () -> Void) throws -> ParkingReport {
        // A fight that lasts longer than the last moment.
        mac.fighterPause = .milliseconds(700)
        mac.fighterFightsBack = course != .windowStaysHidden
        if course == .doesNotQuit { mac.quitEnd = nil }
        if course == .doesNotReopen { mac.opensNothing = [2] }
        let moment = Duration.milliseconds(milliseconds)
        var before = 0
        mac.at(moment) { [mac] in
            before = mac.actions.count
            event()
        }
        let report = try run(course.command)
        let cleaning = zip(mac.actions, mac.actionTimes).dropFirst(before)
            .first { [.killApp, .forget].contains($0.0) }
        // A fight waits 0.2 seconds first, for the last number that Test Fighter prints.
        #expect(try #require(cleaning).1 - moment <= .milliseconds(300))
        return report
    }

    /// `run` checks the order of the clean-up for every moment.
    @Test(arguments: Array(stride(from: 0, through: 5000, by: 100)), Course.allCases)
    func c6_cleansUpWhenAskedToStop(_ milliseconds: Int, _ course: Course) throws {
        let report = try interrupt(course, at: milliseconds) { [mac] in mac.stopWasRequested = true }
        #expect(report.status == 2 && report.lines[0] == "The test was stopped early.")
        #expect(!mac.displays.contains { $0.id == FakeParkingMac.parkingID })
    }

    /// From the moment when the parking display is in its place.
    @Test(arguments: Array(stride(from: 2800, through: 5000, by: 100)), Course.allCases)
    func c6_cleansUpWhenADisplayMoves(_ milliseconds: Int, _ course: Course) throws {
        let report = try interrupt(course, at: milliseconds) { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -500)) }
        #expect(report.status == 1)
        #expect(report.lines.contains("A physical display was connected, disconnected or changed, so the test stopped."))
        #expect(!mac.displays.contains { $0.id == FakeParkingMac.parkingID })
    }

    @Test(arguments: [ParkingCommand.fightsBack(putBack: true), .reopens(putBack: true)])
    func c6_stopsWhenTheOwnerMovesADisplay(_ command: ParkingCommand) throws {
        mac.at(.milliseconds(3200)) { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -500)) }
        let report = try run(command)
        #expect(report.status == 1 && report.lines[0].contains("NOT the same"))
        #expect(mac.origins.count == 1)
    }

    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func c6_stopsIfTheDisplayCannotBeUsed(_ command: ParkingCommand) throws {
        mac.placing = { _, _ in nil }
        let report = try run(command)
        #expect(report.status == 2 && mac.movedWindows.isEmpty)
        #expect(report.lines[0] == "macOS refused to place the parking display.")
    }

    @Test(arguments: [true, false])
    func c6_putsDisplaysBackOnlyIfAsked(_ putBack: Bool) throws {
        mac.onCreate = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1079)) }
        let report = try fight(putBack: putBack)
        #expect(report.status == 1)
        #expect(moves == (putBack ? 10 : 0) && mac.origins.count == (putBack ? 1 : 0))
    }

    // MARK: Refusals

    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func refusesWhenItCannotRun(_ command: ParkingCommand) throws {
        mac.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM"))
        mac.applications += [TestAppKind.fighter, .reopener].map { app(9, $0.name, id: $0.bundleID) }
        mac.missingTestApps = [.fighter, .reopener]
        mac.gatherWindows = nil
        mac.missingDisplayParts = ["CGVirtualDisplay"]
        mac.canNumberWindows = false
        mac.isTrusted = false
        let report = try run(command)
        #expect(report.isRefusal)
        let words = ["OmniWM is running", "gather-windows was not found", "Missing: CGVirtualDisplay",
            "make apps", "is already running", "_AXUIElementGetWindow", "permission to control other applications", "No window was moved"]
        #expect(report.lines.count == words.count)
        for (line, word) in zip(report.lines, words) { #expect(line.contains(word)) }
        #expect(mac.actions.isEmpty)
    }

    @Test func refusesASecondTest() throws {
        mac.lockResult = .busy
        #expect(try fight().isRefusal && reopen().isRefusal)
        #expect(mac.actions.isEmpty)
    }
}
