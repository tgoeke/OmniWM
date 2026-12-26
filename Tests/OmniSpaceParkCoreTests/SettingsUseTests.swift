import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// What `parktest` and `gather-windows` do with the settings. The numbers are those of the acceptance
/// criteria in story S1.08.
@MainActor
@Suite final class SettingsUseTests {
    private let mac = FakeParkingMac()
    private let notesPlace = rect(-2000, 0, 800, 600)
    private let folder = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID())")

    init() throws {
        mac.add(1, notes, notesPlace)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func settings(_ json: String) throws -> Settings { try Settings(json: Data(json.utf8)) }

    private func file(_ json: String) throws -> SettingsFile {
        let file = folder.appending(path: "settings.json")
        try Data(json.utf8).write(to: file)
        return SettingsFile(path: file.path)
    }

    private func run(_ json: String, _ command: ParkingCommand = .apps(["Notes"], putBack: false)) throws -> ParkingReport {
        try #require(ParkingTest(command, on: mac, settings: settings(json))).run()
    }

    /// When a window was moved, and when the hiding was announced.
    private var moves: [Duration] {
        zip(mac.actions, mac.actionTimes).compactMap { if case .position = $0 { $1 } else { nil } }
    }

    // MARK: 2 and 3

    @Test(arguments: [("{}", 20.0, "20 seconds"), (#"{ "parking.timeHidden": 2.5 }"#, 2.5, "2.5 seconds"), (#"{ "parking.timeHidden": 90 }"#, 90, "90 seconds")])
    func c3_hidesForTheChosenTime(_ json: String, _ seconds: Double, _ text: String) throws {
        #expect(try run(json).status == 0)
        let time = try #require(moves.last) - moves[0]
        #expect(time >= .seconds(seconds) && time < .seconds(seconds + 1))
        #expect(mac.messages.contains { $0.contains("Hiding 1 window for \(text). ") })
    }

    @Test func c3_theFightHasTheChosenLimits() throws {
        let report = try run(#"{ "parking.fightMoves": 3 }"#, .fightsBack(putBack: false))
        #expect(report.text.contains("The fight ended after 3 moves"))
        #expect(mac.messages.contains { $0.contains("up to 3 times in 10 seconds.") })
    }

    @Test func c3_everyTimeOfParktestComesFromItsSetting() throws {
        func limits(_ name: String, _ value: Double) throws -> ParkingLimits {
            ParkingLimits(try settings("{ \"parking.\(name)\": \(value) }"))
        }
        #expect(try limits("timeHidden", 3).hidden == .seconds(3))
        #expect(try limits("displaysSettle", 2).quiet == .seconds(2))
        #expect(try limits("displayAppears", 3).appearing == .seconds(3))
        #expect(try limits("displayDisappears", 3).leaving == .seconds(3))
        #expect(try limits("displaysGoBack", 3).goingBack == .seconds(3))
        #expect(try limits("windowArrives", 3).arriving == .seconds(3))
        #expect(try limits("windowsReturn", 3).returning == .seconds(3))
        #expect(try limits("windowsMoveLate", 3).movingLate == .seconds(3))
        #expect(try limits("selfMoves", 3).selfMoves == 3)
        #expect(try limits("ownWindowsAppear", 3).ownWindows == .seconds(3))
        #expect(try limits("pauseBetweenLooks", 0.25).pause == .milliseconds(250))
        #expect(try limits("pauseBetweenReturns", 0.25).returnPause == .milliseconds(250))
        #expect(try limits("pauseBeforeLastLook", 0.25).lastLookPause == .milliseconds(250))
        #expect(try limits("steadyAfterSleep", 3).steady == .seconds(3))
        #expect(try limits("displayMissingAfterSleep", 30).missing == .seconds(30))
        #expect(try limits("longestWaitAfterSleep", 30).waking == .seconds(30))
        #expect(try limits("fightMoves", 3).fightMoves == 3)
        #expect(try limits("fightTime", 3).fightTime == .seconds(3))
        #expect(try limits("pauseBetweenTrialLooks", 0.03).look == .milliseconds(30))
        #expect(try limits("testAppOpens", 3).opening == .seconds(3))
        #expect(try limits("testAppQuits", 3).quitting == .seconds(3))
        #expect(try limits("testAppCloses", 3).closing == .seconds(3))
        #expect(try limits("testAppRests", 3).resting == .seconds(3))
        #expect(try limits("testAppLastOutput", 3).lastOutput == .seconds(3))
    }

    @Test func c3_everyTimeOfTheRescueComesFromItsSetting() throws {
        let limits = Limits(try settings("""
            { "rescue.request": 0.5, "rescue.reading": 3, "rescue.moving": 5, "rescue.whole": 6,
              "rescue.pauseBeforeLastLook": 0.3, "rescue.lastWindowList": 0.7, "rescue.macOSDoesNotAnswer": 7 }
            """))
        #expect(limits.request == .milliseconds(500) && limits.reading == .seconds(3) && limits.moving == .seconds(5))
        #expect(limits.whole == .seconds(6) && limits.settle == .milliseconds(300))
        #expect(limits.lastLook == .milliseconds(700) && limits.watchdog == .seconds(7))
    }

    /// The run has used up its time, and macOS needs half a second for the list. A longer
    /// `rescue.lastWindowList` is used even if `rescue.request` is shorter.
    @Test(arguments: [(3.0, true), (0.1, false)])
    func c3_theWindowListHasTheChosenTime(_ seconds: Double, _ arrives: Bool) throws {
        let limits = Limits(try settings("""
            { "rescue.request": 0.1, "rescue.lastWindowList": \(seconds), "rescue.macOSDoesNotAnswer": 12,
              "check.rescueTime": 13 }
            """))
        let mac = FakeMac(listTakes: 0.5)
        let report = Gather(try GatherOptions(["--dry-run"]), limits: limits, start: .now - limits.whole).run(on: mac)
        #expect(report.text.contains("macOS gave no complete window list") != arrives, "\(report.text)")
    }

    // MARK: 4

    /// The Mac sleeps after a minute, and Ctrl-C asks for the windows back. Gives the time from waking to
    /// the first move.
    private func returnAfterSleep(_ json: String, _ onWaking: @escaping () -> Void) throws -> Duration {
        var woke = Duration.zero
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30), onWaking: onWaking)
            mac.stopWasRequested = true
            woke = mac.now
        }
        _ = try run(json, .apps(["Notes"], putBack: false, hold: 10))
        return try #require(moves.first { $0 > .seconds(50) }) - woke
    }

    private func expect(_ time: Duration, about seconds: Int) {
        #expect(time >= .seconds(seconds) && time < .seconds(seconds + 1), "\(time)")
    }

    @Test(arguments: [("{}", 5), (#"{ "parking.steadyAfterSleep": 9 }"#, 9)])
    func c4_waitsForSteadyDisplays(_ json: String, _ seconds: Int) throws {
        expect(try returnAfterSleep(json) {}, about: seconds)
        #expect(mac.frame(of: 1) == notesPlace)
    }

    @Test(arguments: [("{}", 15), (#"{ "parking.displayMissingAfterSleep": 30 }"#, 30)], [true, false])
    func c4_waitsLongerIfADisplayIsMissingOrHasMoved(_ wait: (json: String, seconds: Int), isMissing: Bool) throws {
        let time = try returnAfterSleep(wait.json) { [mac] in
            if isMissing { mac.displays.removeAll { $0.id == 4 } } else { mac.move(4, to: CGPoint(x: 3360, y: 0)) }
        }
        expect(time, about: wait.seconds)
        #expect(mac.frame(of: 1) == notesPlace)
    }

    @Test(arguments: [("{}", 120, "2 minutes"), (#"{ "parking.longestWaitAfterSleep": 45 }"#, 45, "45 seconds")])
    func c4_stopsWaiting(_ json: String, _ seconds: Int, _ text: String) throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30))
            for second in 0..<400 { mac.after(.seconds(second)) { mac.move(4, to: CGPoint(x: 3360, y: second % 2)) } }
        }
        let report = try run(json, .apps(["Notes"], putBack: false, hold: 10))
        expect(try #require(moves.first { $0 > .seconds(50) }) - .seconds(90), about: seconds)
        #expect(report.text.contains("The displays did not become steady within \(text) after the Mac woke"))
        #expect(report.text.contains("The displays did not become steady within \(text)."))
    }

    /// Ten steady seconds with a missing display are not enough when the time is up.
    @Test func c4_aMissingDisplayIsNotSteadyAtTheLimit() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30)) { mac.displays.removeAll { $0.id == 3 } }
            for second in stride(from: 0, through: 110, by: 2) {
                mac.after(.seconds(second)) { mac.move(4, to: CGPoint(x: 3360, y: second % 4 == 0 ? -1079 : 0)) }
            }
        }
        #expect(try run("{}", .apps(["Notes"], putBack: false, hold: 10)).text.contains("did not become steady"))
    }

    /// The longest times that fit together leave room for slow looks and for a display that vanishes late.
    @Test(arguments: [
        #"{ "parking.displayMissingAfterSleep": 114.9 }"#,
        #"{ "parking.steadyAfterSleep": 10, "parking.displayMissingAfterSleep": 10, "parking.longestWaitAfterSleep": 20.1 }"#,
    ], [Duration.zero, .milliseconds(45)])
    func c4_theLongestAcceptedTimesStillWork(_ json: String, look: Duration) throws {
        for isMissing in [true, false] {
            let crashed = try crash()
            if isMissing { crashed.displays.removeAll { $0.id == 4 } }
            crashed.lookTakes = look
            let report = ParkingRestore(on: crashed, settings: try file(json)).run()
            #expect(crashed.frame(of: 1) == notesPlace && !report.text.contains("did not become steady"))
        }
    }

    @Test(arguments: [Duration.zero, .milliseconds(45)])
    func c4_aDisplayThatVanishesLateIsWaitedFor(look: Duration) throws {
        mac.lookTakes = look
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30)) { mac.after(.seconds(1)) { mac.displays.removeAll { $0.id == 4 } } }
        }
        let report = try run(
            #"{ "parking.displayMissingAfterSleep": 114.9 }"#, .apps(["Notes"], putBack: false, hold: 10))
        #expect(!report.text.contains("did not become steady"))
        #expect(mac.frame(of: 1) == notesPlace)
    }

    private func crash() throws -> FakeParkingMac {
        var crashed: FakeParkingMac?
        mac.at(.seconds(60)) { [mac] in crashed = mac.afterCrash() }
        _ = try run("{}", .apps(["Notes"], putBack: false, hold: 10))
        return try #require(crashed)
    }

    @Test(arguments: [
        ("{}", 5, 15), (#"{ "parking.steadyAfterSleep": 8, "parking.displayMissingAfterSleep": 20 }"#, 8, 20),
    ], ["there", "missing", "moved"])
    func c4_restoreWaitsInTheSameWay(_ wait: (json: String, steady: Int, missing: Int), display: String) throws {
        let crashed = try crash()
        if display == "missing" { crashed.displays.removeAll { $0.id == 4 } }
        if display == "moved" { crashed.move(4, to: CGPoint(x: 3360, y: 0)) }
        _ = ParkingRestore(on: crashed, settings: try file(wait.json)).run()
        expect(try #require(crashed.actionTimes.first { $0 > .zero }), about: display == "there" ? wait.steady : wait.missing)
        #expect(crashed.frame(of: 1) == notesPlace)
    }

    /// Restore starts right after the crash, and macOS moves the window when it is already back.
    @Test(arguments: [false, true])
    func c4_restoreWatchesForLateMoves(_ isInput: Bool) throws {
        mac.windowsByNumber[1]?.frame = rect(-2301, 624, 1680, 930)
        let crashed = try crash()
        crashed.at(.milliseconds(4500)) { [crashed] in
            #expect(crashed.frame(of: 1) == rect(-2301, 624, 1680, 930))
            crashed.windowsByNumber[1]?.frame.origin = CGPoint(x: -2160, y: 624)
            if isInput { crashed.lastInput = crashed.awake }
        }
        let report = ParkingRestore(on: crashed, settings: try file(#"{ "parking.steadyAfterSleep": 1 }"#)).run()
        #expect(crashed.now > .milliseconds(4500))
        #expect(crashed.frame(of: 1)?.minX == (isInput ? -2160 : -2301), "\(report.text)")
        #expect((crashed.saved != nil) == isInput && report.status == (isInput ? 1 : 0), "\(report.text)")
    }

    /// The window at an edge is on another Space for a moment, just when the late moves are waited for.
    @Test func c4_restoreWatchesAWindowThatIsNotListed() throws {
        mac.windowsByNumber[1]?.frame = rect(-2301, 624, 1680, 930)
        let crashed = try crash()
        crashed.onMove = { [crashed] _ in
            crashed.windowsByNumber[1]?.isReported = false
            // Not listed at the second look, and listed again at the last one.
            crashed.after(.milliseconds(600)) { crashed.windowsByNumber[1]?.isReported = true }
        }
        crashed.at(.milliseconds(4500)) { [crashed] in
            crashed.onMove = { _ in }
            crashed.windowsByNumber[1]?.frame.origin = CGPoint(x: -2160, y: 624)
        }
        let report = ParkingRestore(on: crashed, settings: try file(#"{ "parking.steadyAfterSleep": 1 }"#)).run()
        crashed.wait(.seconds(10))
        #expect(crashed.frame(of: 1)?.minX == -2301 || crashed.saved != nil, "\(report.text)")
    }

    /// For a moment, macOS and the application both leave the window out, as if it was closed.
    @Test func c4_restoreForgetsNoWindowThatSeemedClosed() throws {
        let crashed = try crash()
        crashed.onMove = { [crashed] number in
            guard number == 1, var window = crashed.windowsByNumber[1] else { return }
            crashed.onMove = { _ in }
            crashed.windowsByNumber[1] = nil
            window.frame.origin = CGPoint(x: 100, y: 100)
            crashed.after(.milliseconds(700)) { crashed.windowsByNumber[1] = window }
        }
        let report = ParkingRestore(on: crashed, settings: try file("{}")).run()
        #expect(crashed.frame(of: 1)?.minX == 100 && crashed.saved != nil, "\(report.text)")
    }

    /// The window seems closed only at the last look.
    @Test func c4_restoreForgetsNoWindowThatSeemedClosedAtTheEnd() throws {
        var last = Duration.zero
        let first = try crash()
        let second = first.afterCrash()
        first.ignoresMoves = [1]
        let start = first.now
        first.onAsk = { last = first.now - start }
        _ = ParkingRestore(on: first, settings: try file("{}")).run()

        second.ignoresMoves = [1]
        var wasClosed = false
        second.after(last - .milliseconds(50)) {
            guard let window = second.windowsByNumber.removeValue(forKey: 1) else { return }
            wasClosed = true
            second.after(.milliseconds(200)) { second.windowsByNumber[1] = window }
        }
        let report = ParkingRestore(on: second, settings: try file("{}")).run()
        #expect(wasClosed && second.saved != nil, "\(report.text)")
    }

    /// One window is closed for good. The other seems closed a moment later, while the first is looked at again.
    @Test func c4_restoreLooksTwiceAtEachWindowThatSeemsClosed() throws {
        mac.add(9, notes, rect(200, 200, 800, 600))
        var crashed: FakeParkingMac?
        mac.at(.seconds(60)) { [mac] in crashed = mac.afterCrash() }
        _ = try run("{}", .apps(nil, putBack: false, hold: 10))
        let first = try #require(crashed)
        let second = first.afterCrash()
        let numbers = try #require(first.saved.flatMap(SavedWindows.init)).windows.map(\.number)
        try #require(numbers.count >= 2)
        let (one, other) = (numbers[0], numbers[1])
        for mac in [first, second] { mac.ignoresMoves = Set(numbers) }
        let start = first.now
        var times: [Duration] = []
        first.onAsk = { times.append(first.now - start) }
        _ = ParkingRestore(on: first, settings: try file("{}")).run()

        let last = try #require(times.last)
        second.after(last - .milliseconds(50)) { second.windowsByNumber[one] = nil }
        second.after(last + .milliseconds(100)) {
            guard let window = second.windowsByNumber.removeValue(forKey: other) else { return }
            second.after(.milliseconds(400)) { second.windowsByNumber[other] = window }
        }
        let report = ParkingRestore(on: second, settings: try file("{}")).run()
        let left = try #require(second.saved.flatMap(SavedWindows.init), "\(report.text)").windows.map(\.number)
        #expect(left.contains(other) && !left.contains(one), "\(report.text)")
    }

    /// One window closes right before the last look. While it is looked at again, another one that is back is moved, or
    /// seems closed.
    @Test(arguments: [false, true])
    func c4_restoreKeepsThePlaceOfAWindowThatMovedDuringTheLastPause(_ seemsClosed: Bool) throws {
        let (second, numbers, last) = try twoWindowsAtTheLastLook()
        second.after(last - .milliseconds(50)) { second.windowsByNumber[numbers[0]] = nil }
        second.after(last + .milliseconds(100)) {
            if seemsClosed {
                second.windowsByNumber[numbers[1]] = nil
            } else {
                second.windowsByNumber[numbers[1]]?.frame.origin = CGPoint(x: 700, y: 700)
            }
        }
        let report = ParkingRestore(on: second, settings: try file("{}")).run()
        let left = try #require(second.saved.flatMap(SavedWindows.init), "\(report.text)").windows.map(\.number)
        #expect(left == [numbers[1]] && report.status == 1, "\(report.text)")
    }

    /// One window closes right before the last look, and another one comes back from being gone just then. It is moved
    /// while the first is looked at again.
    @Test func c4_restoreLooksAgainAtAWindowThatSeemedGoneBefore() throws {
        let (second, numbers, last) = try twoWindowsAtTheLastLook()
        let place = try #require(second.saved.flatMap(SavedWindows.init)?.windows.first { $0.number == numbers[1] }).frame
        var window = try #require(second.windowsByNumber[numbers[1]])
        second.windowsByNumber[numbers[1]] = nil
        window.frame = place
        second.after(last - .milliseconds(50)) {
            second.windowsByNumber[numbers[0]] = nil
            second.windowsByNumber[numbers[1]] = window
        }
        second.after(last + .milliseconds(100)) {
            #expect(second.saved != nil)
            second.windowsByNumber[numbers[1]]?.frame.origin = CGPoint(x: 700, y: 700)
        }
        let report = ParkingRestore(on: second, settings: try file("{}")).run()
        #expect(second.windowsByNumber[numbers[1]]?.frame.origin == CGPoint(x: 700, y: 700))
        let left = try #require(second.saved.flatMap(SavedWindows.init), "\(report.text)").windows.map(\.number)
        #expect(left.contains(numbers[1]) && report.status == 1, "\(report.text)")
    }

    /// A display changes for good or for a moment, or the Mac sleeps, during the pause before the very last look.
    @Test(arguments: ["changes", "changes for a moment", "sleeps"])
    func c4_restoreKeepsEveryPlaceIfTheDisplaysChangeAtTheEnd(_ event: String) throws {
        let (second, numbers, last) = try twoWindowsAtTheLastLook()
        let saved = second.saved
        second.after(last - .milliseconds(50)) { second.windowsByNumber[numbers[0]] = nil }
        second.after(last + .milliseconds(100)) {
            guard event != "sleeps" else { return second.sleep(for: .seconds(30)) }
            second.move(2, to: CGPoint(x: 100, y: -1890))
            if event == "changes for a moment" { second.move(2, to: CGPoint(x: 0, y: -1890)) }
        }
        let report = ParkingRestore(on: second, settings: try file("{}")).run()
        #expect(second.saved == saved && report.status == 1, "\(report.text)")
        #expect(report.lines == [
            "The displays changed or the Mac slept at the end, so the windows may not be in their place.",
            "The saved positions were kept. Run parktest restore again.",
        ])
    }

    /// While the application of the last window is slow to answer, the first one moves, closes or gets another owner.
    @Test(arguments: ["moves", "closes", "changes its owner", "gives no list", "stays"])
    func c4_restoreChecksEveryWindowOnceMoreAfterSlowApplications(_ event: String) throws {
        let (second, numbers, last) = try twoWindowsAtTheLastLook()
        let saved = try #require(second.saved.flatMap(SavedWindows.init))
        var asks = 0
        second.onAsk = {
            guard second.now >= last else { return }
            asks += 1
            guard asks == 2 else { return }
            switch event {
            case "moves": second.windowsByNumber[numbers[0]]?.frame.origin = CGPoint(x: 700, y: 700)
            case "closes": second.windowsByNumber[numbers[0]] = nil
            case "changes its owner": second.windowsByNumber[numbers[0]]?.pid = 77
            case "gives no list": second.givesList = false
            default: break
            }
        }
        let report = ParkingRestore(on: second, settings: try file("{}")).run()
        #expect(asks == 2)
        let left = second.saved.flatMap(SavedWindows.init)?.windows.map(\.number)
        switch event {
        case "stays": #expect(left == nil && report.status == 0, "\(report.text)")
        case "gives no list": #expect(left == saved.windows.map(\.number) && report.status == 1, "\(report.text)")
        default: #expect(left == [numbers[0]] && report.status == 1, "\(report.text)")
        }
    }

    /// The same at the end of a test: the first window moves, closes or gets another owner, or something happens to
    /// the displays, while the application of the last window answers.
    @Test(arguments: ["moves", "closes", "changes its owner", "display", "display for a moment", "sleep", "no displays", "nothing"])
    func c4_aTestChecksEverythingOnceMoreAtItsEnd(_ event: String) throws {
        func start() -> FakeParkingMac {
            let mac = FakeParkingMac()
            mac.add(1, notes, notesPlace)
            mac.add(3, safari, rect(3500, 200, 900, 700))
            // As on the desk: macOS shifts a display when the parking display comes, and again when it goes.
            mac.onCreate = { mac.move(3, to: CGPoint(x: -4080, y: -1890)) }
            mac.onRemove = { mac.after(.milliseconds(300)) { mac.move(3, to: CGPoint(x: -240, y: -1890)) } }
            return mac
        }
        func run(_ mac: FakeParkingMac) throws -> ParkingReport {
            try #require(ParkingTest(.apps(nil, putBack: true), on: mac, settings: Settings())).run()
        }
        let first = start()
        var count = 0
        first.onAsk = { count += 1 }
        _ = try run(first)
        #expect(first.saved == nil && first.displays.map(\.frame) == deskDisplays.map(\.frame))

        let mac = start()
        var asks = 0
        mac.onAsk = {
            asks += 1
            guard asks == count else { return }
            switch event {
            case "moves": mac.windowsByNumber[1]?.frame.origin = CGPoint(x: 700, y: 700)
            case "closes": mac.windowsByNumber[1] = nil
            case "changes its owner": mac.windowsByNumber[1]?.pid = 77
            case "display", "display for a moment":
                mac.move(2, to: CGPoint(x: 100, y: -1890))
                if event != "display" { mac.move(2, to: CGPoint(x: 0, y: -1890)) }
            case "sleep": mac.sleep(for: .seconds(30))
            case "no displays": mac.cannotListDisplays = true
            default: break
            }
        }
        let report = try run(mac)
        #expect(asks == count)
        let left = mac.saved.flatMap(SavedWindows.init)?.windows.map(\.number)
        let note = "The displays changed or the Mac slept at the end, so the place of every window is still saved. Run "
            + "parktest restore to try again."
        switch event {
        case "nothing": #expect(left == nil && !report.lines.contains(note), "\(report.text)")
        case "moves", "closes", "changes its owner": #expect(left == [1] && report.status == 1, "\(report.text)")
        default: #expect(left?.sorted() == [1, 3] && report.lines.contains(note) && report.status != 0, "\(report.text)")
        }
    }

    /// Two windows after a crash, and the time from the start of `restore` to its last look at them.
    private func twoWindowsAtTheLastLook() throws -> (mac: FakeParkingMac, numbers: [Int], last: Duration) {
        mac.add(9, notes, rect(200, 200, 800, 600))
        var crashed: FakeParkingMac?
        mac.at(.seconds(60)) { [mac] in crashed = mac.afterCrash() }
        _ = try run("{}", .apps(nil, putBack: false, hold: 10))
        let first = try #require(crashed)
        let second = first.afterCrash()
        let numbers = try #require(first.saved.flatMap(SavedWindows.init)).windows.map(\.number)
        try #require(numbers.count == 2)
        var last = Duration.zero
        let start = first.now
        first.onAsk = { last = first.now - start }
        #expect(ParkingRestore(on: first, settings: try file("{}")).run().status == 0)
        try #require(first.saved == nil)
        return (second, numbers, last)
    }

    /// The owner drags a window that is back, at any time in the seconds that `restore` takes. Then a display
    /// changes for a moment, or not.
    @Test(arguments: [1500, 1700, 1900, 2100, 2500, 4000], [true, false])
    func c4_restoreDoesNotUndoADrag(_ milliseconds: Int, _ isDisplayChanged: Bool) throws {
        mac.windowsByNumber[1]?.frame = rect(-2301, 624, 1680, 930)
        let crashed = try crash()
        var actionsBefore: Int?
        func drag() {
            guard crashed.frame(of: 1) == rect(-2301, 624, 1680, 930) else {
                crashed.after(.milliseconds(50), drag)
                return
            }
            crashed.lastInput = crashed.awake
            crashed.windowsByNumber[1]?.frame.origin = CGPoint(x: -1900, y: 500)
            actionsBefore = crashed.actions.count
            guard isDisplayChanged else { return }
            let displays = crashed.displays
            crashed.after(.milliseconds(600)) { crashed.displays.removeAll { $0.id == 4 } }
            crashed.after(.milliseconds(900)) { crashed.displays = displays }
        }
        crashed.at(.milliseconds(milliseconds), drag)
        let report = ParkingRestore(on: crashed, settings: try file(#"{ "parking.steadyAfterSleep": 1 }"#)).run()
        let before = try #require(actionsBefore)
        #expect(!crashed.actions[before...].contains(.position(1, CGPoint(x: -2301, y: 624))), "\(report.text)")
        #expect(crashed.frame(of: 1)?.minX == -1900 && crashed.saved != nil, "\(report.text)")
    }

    @Test func c4_restoreStopsWaiting() throws {
        let crashed = try crash()
        for second in 0..<400 { crashed.at(.seconds(second)) { crashed.move(4, to: CGPoint(x: 3360, y: second % 2)) } }
        let report = ParkingRestore(on: crashed, settings: try file(#"{ "parking.longestWaitAfterSleep": 45 }"#)).run()
        expect(crashed.now, about: 45)
        #expect(report.status == 2 && report.text.contains("within 45 seconds") && crashed.actions.isEmpty)
        #expect(report.lines.last == "  parking.longestWaitAfterSleep: 45 s, default 120 s")
    }

    // MARK: 5 and 6

    @Test func c5_listsTheSettings() throws {
        #expect(try ParkingCommand(["settings"]) == .settings)
        for option in ["--put-back", "--hold", "x"] { #expect(throws: ParkingCommand.Bad.self) { try ParkingCommand(["settings", option]) } }
        let good = try #require(ParkingReport.withoutMac(.settings, settings: file(#"{ "parking.timeHidden": 5 }"#)))
        #expect(good.status == 0 && good.lines.contains { $0.hasPrefix("* parking.timeHidden: 5 s") })
        let bad = try #require(ParkingReport.withoutMac(.settings, settings: file("no")))
        #expect(bad.status == 2 && bad.lines.contains { $0.hasPrefix("  parking.timeHidden: 20 s") })
        #expect(ParkingTest(.settings, on: mac, settings: Settings()) == nil)
    }

    @Test(arguments: [
        ParkingCommand.plan, .own(putBack: false), .apps(["Notes"], putBack: false), .fightsBack(putBack: false),
        .reopens(putBack: false),
    ])
    func c6_aBadFileStopsEveryTest(_ command: ParkingCommand) throws {
        #expect(ParkingReport.withoutMac(command, settings: try file("{}")) == nil)
        let report = try #require(ParkingReport.withoutMac(command, settings: file(#"{ "parking.timeHidden": 0 }"#)))
        #expect(report.status == 2 && report.isRefusal)
        #expect(report.text.contains("parking.timeHidden must be a number of seconds from 1 to 3600, not 0"))
        #expect(report.text.contains("No window was moved and no display was created."))
    }

    // MARK: 7

    @Test(arguments: ["no", #"{ "parking.steadyAfterSleep": 50 }"#, #"{ "parking.steadyAfterSleep": 2, "x": 1 }"#])
    func c7_restoreWorksWithABadFile(_ json: String) throws {
        let crashed = try crash()
        #expect(crashed.frame(of: 1) != notesPlace)
        let file = try file(json)
        #expect(ParkingReport.withoutMac(.restore, settings: file) == nil)
        let report = ParkingRestore(on: crashed, settings: file).run()
        #expect(report.status == 0 && crashed.frame(of: 1) == notesPlace && crashed.saved == nil)
        #expect(crashed.messages.first == "\(try #require(file.problem))\nThe defaults are used.")
        expect(try #require(crashed.actionTimes.first), about: 5)
        #expect(!report.text.contains("Changed settings"))
    }

    // MARK: 8 and 9

    @Test func c8_theResultsNameEachChangedSetting() throws {
        let json = #"{ "parking.timeHidden": 5, "parking.windowsReturn": 12, "check.stopEnds": 9 }"#
        #expect(try run(json).lines.suffix(3) == [
            "Changed settings:", "  parking.timeHidden: 5 s, default 20 s", "  parking.windowsReturn: 12 s, default 10 s",
        ])
        #expect(try !run("{}").text.contains("Changed settings"))
        let report = ParkingRestore(on: try crash(), settings: try file(json)).run()
        #expect(report.status == 0 && report.lines.suffix(3).first == "Changed settings:")
    }

    @Test func c9_theOptionWins() throws {
        let report = try run(#"{ "parking.timeHidden": 5 }"#, .apps(["Notes"], putBack: false, hold: 10))
        #expect(report.status == 0 && mac.now >= .seconds(600))
        #expect(mac.messages.contains { $0.contains("for 10 minutes.") })
        // The setting was not used.
        #expect(!report.text.contains("Changed settings"))
    }
}
