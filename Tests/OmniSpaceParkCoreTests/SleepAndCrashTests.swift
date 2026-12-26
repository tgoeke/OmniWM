import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore
@testable import OmniSpaceParkMac

/// The numbers are those of the acceptance criteria in story S1.06. The Mac does not sleep, and
/// nothing is killed.
@MainActor
@Suite struct SleepAndCrashTests {
    private let mac = FakeParkingMac()
    private let notesPlace = rect(-2000, 0, 800, 600)
    private let safariPlace = rect(3500, 200, 900, 700)
    private let both = ParkingCommand.apps(["Notes", "Safari"], putBack: false, hold: 10)

    init() {
        mac.add(1, notes, notesPlace)
        mac.add(3, safari, safariPlace)
    }

    private func run(_ command: ParkingCommand? = nil) throws -> ParkingReport {
        let report = try #require(ParkingTest(command ?? both, on: mac, settings: Settings())).run()
        #expect(mac.creations <= 1)
        return report
    }

    private func restore(_ mac: FakeParkingMac) -> ParkingReport {
        let before = mac.actions.count
        let report = ParkingRestore(on: mac, settings: SettingsFile(path: "/no/such/file")).run()
        #expect(!mac.actions[before...].contains { if case .origins = $0 { true } else { $0 == .create || $0 == .remove } })
        return report
    }

    /// The Mac after `parktest` was killed in the middle of a test.
    private func crash(_ command: ParkingCommand? = nil, at time: Duration = .seconds(60)) throws -> FakeParkingMac {
        var crashed: FakeParkingMac?
        mac.at(time) { [mac] in crashed = mac.afterCrash() }
        _ = try run(command)
        return try #require(crashed)
    }

    private func places(_ mac: FakeParkingMac) -> [CGRect?] { [mac.frame(of: 1), mac.frame(of: 3)] }

    private var positionTimes: [Duration] {
        zip(mac.actions, mac.actionTimes).compactMap { if case .position = $0 { $1 } else { nil } }
    }

    private func saved(_ mac: FakeParkingMac) throws -> SavedWindows {
        try #require(mac.saved.flatMap(SavedWindows.init))
    }

    // MARK: 1

    @Test(arguments: [1, 10, 60], [true, false])
    func c1_holdsTheWindowsForTheChosenTime(_ minutes: Int, own: Bool) throws {
        let command = own ? ParkingCommand.own(putBack: false, hold: minutes) : .apps(["Notes"], putBack: false, hold: minutes)
        #expect(try run(command).status == 0)
        #expect(mac.now >= .seconds(60 * minutes) && mac.now < .seconds(60 * minutes + 20))
        #expect(mac.messages.contains { $0.contains(minutes == 1 ? "for 1 minute." : "for \(minutes) minutes.") })
    }

    @Test func c1_ctrlCEndsALongHold() throws {
        mac.at(.seconds(1000)) { [mac] in mac.stopWasRequested = true }
        let report = try run(.apps(["Notes", "Safari"], putBack: false, hold: 60))
        #expect(report.lines[0] == "The test was stopped early." && report.status == 2)
        #expect(mac.now < .seconds(1010))
        #expect(places(mac) == [notesPlace, safariPlace] && mac.saved == nil)
    }

    /// The hour of sleep counts.
    @Test func c1_sleepUsesUpTheTime() throws {
        mac.at(.seconds(60)) { [mac] in mac.sleep(for: .seconds(3600)) }
        #expect(try run().status == 0)
        #expect(mac.now > .seconds(3665) && mac.now < .seconds(3675))
    }

    // MARK: 2

    /// macOS announces sleep some seconds before, and Ctrl-C comes at the same time.
    @Test func c2_movesNothingBetweenTheAnnouncementAndTheSleep() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.announceSleep()
            mac.stopWasRequested = true
            mac.after(.seconds(10)) { mac.sleep(for: .seconds(30)) }
        }
        _ = try run()
        let first = try #require(positionTimes.first { $0 > .seconds(50) })
        #expect(first >= .seconds(105) && first < .seconds(106))
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    /// The Mac runs with its screens off, sometimes without any monitor, before it really wakes.
    @Test(arguments: [112, 118, 300], [true, false])
    func c2_aDarkWakeIsNotTheWaking(_ seconds: Int, hasMain: Bool) throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30), news: .noWaking) {
                mac.isScreenAsleep = true
                mac.displays.removeAll { $0.id <= 4 && ($0.id > 2 || !hasMain) }
            }
            mac.after(.seconds(seconds)) { mac.wake() }
            mac.after(.seconds(seconds + 4)) {
                let missing = deskDisplays.filter { display in !mac.displays.contains { $0.id == display.id } }
                mac.displays += missing
            }
        }
        let report = try run()
        #expect(report.status == 0 && mac.now >= .seconds(600))
        #expect(!positionTimes.contains { $0 > .seconds(50) && $0 < .seconds(600) })
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    /// Even if macOS does not say that the screens are off, the two minutes start again at the waking.
    @Test func c2_countsTheTwoMinutesFromTheWaking() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30), news: .noWaking) { mac.displays.removeAll { $0.id == 3 } }
            mac.after(.seconds(112)) { mac.wake() }
            mac.after(.seconds(116)) { mac.displays.append(deskDisplays[2]) }
        }
        #expect(try run().status == 0)
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    /// Three monitors are back at once, and one needs longer than the five seconds.
    @Test func c2_waitsLongerForAMissingDisplay() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30)) { mac.displays.removeAll { $0.id == 3 } }
            mac.after(.seconds(8)) { mac.displays.append(deskDisplays[2]) }
        }
        #expect(try run().status == 0)
        #expect(places(mac) == [notesPlace, safariPlace] && mac.saved == nil)
    }

    @Test func c2_returnsWindowsAgainThatMovedDuringSleep() throws {
        var isLate = true
        mac.onMove = { [mac] number in
            if number == 1, mac.sleeps == 1, isLate {
                // Notes changes its window a moment later, as some applications do.
                isLate = false
                mac.after(.milliseconds(300)) { mac.windowsByNumber[1]?.frame.size.width = 500 }
            }
            // Notes is back, and Safari is on its way.
            guard number == 3, mac.sleeps == 0, mac.stopWasRequested else { return }
            mac.sleep(for: .seconds(30)) { mac.windowsByNumber[1]?.frame.origin = CGPoint(x: 100, y: 100) }
        }
        mac.at(.seconds(60)) { [mac] in mac.stopWasRequested = true }
        _ = try run()
        #expect(mac.sleeps == 1)
        #expect(places(mac) == [notesPlace, safariPlace] && mac.saved == nil)
    }

    @Test func c2_returnsWindowsAgainAfterSleepDuringTheRemoval() throws {
        mac.onRemove = { [mac] in
            mac.after(.milliseconds(500)) {
                mac.sleep(for: .seconds(90)) {
                    mac.displays.removeAll { $0.id == 3 }
                    mac.windowsByNumber[1]?.frame.origin = CGPoint(x: 100, y: 100)
                }
                mac.after(.seconds(3)) { mac.displays.append(deskDisplays[2]) }
            }
        }
        #expect(try run().status == 0)
        #expect(places(mac) == [notesPlace, safariPlace] && mac.saved == nil)
    }

    /// The Mac sleeps after the request, before the window has arrived.
    @Test func c2_correctsNoWindowBeforeTheDisplaysAreSteady() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.stopWasRequested = true
            mac.ignoresMoves = [1, 3]
            mac.after(.milliseconds(300)) {
                mac.sleep(for: .seconds(30)) { mac.displays.removeAll { $0.id == 3 } }
                mac.ignoresMoves = []
                mac.after(.seconds(4)) { mac.displays.append(deskDisplays[2]) }
            }
        }
        _ = try run()
        let requests = zip(mac.actions, mac.actionTimes).filter { action, time in
            switch action {
            case .position, .size: time > .milliseconds(60_300)
            default: false
            }
        }
        #expect(try #require(requests.first).1 >= .milliseconds(99_300))
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    /// The number of a display is not the same after sleep.
    @Test func c2_knowsAPutBackDisplayByItsKey() throws {
        mac.at(.seconds(60)) { [mac] in mac.sleep(for: .seconds(30)) { mac.change(4) { $0.id = 14 } } }
        mac.onRemove = { [mac] in mac.move(14, to: .zero) }
        let report = try run(.apps(["Notes", "Safari"], putBack: true, hold: 10))
        #expect(mac.origins.last?[14] == CGPoint(x: 3360, y: -1079))
        #expect(report.text.contains("then it was put back") && !report.text.contains("then it went back by itself"))
        #expect(report.text.contains("The put-back lasts only until parktest ends."))
    }

    @Test(arguments: [FakeParkingMac.News.onTime, .late])
    func c2_continuesWhenEverythingIsAsBefore(_ news: FakeParkingMac.News) throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30), news: news) { mac.displays.removeAll { $0.id == 3 || $0.id == 4 } }
            mac.after(.seconds(4)) { mac.displays.insert(deskDisplays[2], at: 2) }
            mac.after(.seconds(8)) { mac.displays.insert(deskDisplays[3], at: 3) }
        }
        let report = try run()
        #expect(report.status == 0)
        #expect(mac.now >= .seconds(600))
        #expect(report.text.contains("The Mac slept for 30.0 seconds."))
        #expect(report.text.contains("  Notes from U32J59x: at (5052, 1959), 800 x 600 points, on OmniSpaceWM Parking"))
        #expect(report.text.contains("not listed by macOS while the Mac slept or woke"))
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    /// Ctrl-C is remembered, but nothing moves before the displays were steady for five seconds.
    @Test func c2_returnsNothingUntilTheDisplaysAreSteady() throws {
        var steadySince = Duration.zero
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30))
            mac.stopWasRequested = true
            for second in stride(from: 0, through: 12, by: 3) {
                mac.after(.seconds(second)) {
                    mac.move(4, to: CGPoint(x: 3360, y: second == 12 ? -1079 : second))
                    steadySince = mac.now
                }
            }
        }
        let report = try run()
        #expect(report.lines[0] == "The test was stopped early.")
        let times = zip(mac.actions, mac.actionTimes).filter { action, time in
            if case .position = action { time > .seconds(50) } else { false }
        }.map(\.1)
        let first = try #require(times.first)
        #expect(steadySince == .seconds(102))
        #expect(first >= steadySince + .seconds(5) && first < steadySince + .seconds(6))
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    /// A change and its opposite between two looks.
    @Test func c2_countsAShortChange() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30))
            mac.stopWasRequested = true
            mac.after(.milliseconds(4010)) {
                mac.move(4, to: .zero)
                mac.move(4, to: CGPoint(x: 3360, y: -1079))
            }
        }
        _ = try run()
        #expect(mac.now >= .seconds(99))
    }

    @Test func c2_stopsAfterTwoMinutesWithoutSteadyDisplays() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(3000))
            mac.displays.removeAll { $0.id == 3 }
            for second in stride(from: 0, through: 118, by: 2) {
                mac.after(.seconds(second)) { mac.move(4, to: CGPoint(x: 3360, y: -1079 + (second % 4 == 0 ? 0 : 5))) }
            }
        }
        let report = try run()
        #expect(report.status == 1)
        #expect(report.text.contains("The displays did not become steady within 2 minutes after the Mac woke"))
        #expect(mac.awake >= .seconds(180) && mac.awake < .seconds(200))
        // Its display is not there.
        #expect(mac.frame(of: 1) == rect(0, 30, 800, 600))
        #expect(mac.saved == nil)
    }

    @Test func c2_startsAgainWhenTheMacSleepsAgain() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30))
            mac.stopWasRequested = true
            mac.after(.seconds(3)) { mac.sleep(for: .seconds(1000)) }
        }
        let report = try run()
        #expect(report.text.contains("The Mac slept for 1030.0 seconds."))
        #expect(mac.awake >= .seconds(68) && mac.awake < .seconds(72))
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    @Test func c2_doesNotWaitForeverForNewsOfWaking() throws {
        mac.at(.seconds(60)) { [mac] in mac.sleep(for: .seconds(30), news: .noWaking) }
        #expect(try run().status == 0)
        #expect(mac.saved == nil)
    }

    @Test func c2_aDisplayThatIsGoneAfterSleepEndsTheTest() throws {
        mac.at(.seconds(60)) { [mac] in mac.sleep(for: .seconds(30)) { mac.displays.removeAll { $0.id == 3 } } }
        let report = try run()
        #expect(report.status == 1 && mac.now < .seconds(120))
        #expect(report.text.contains("was connected, disconnected or changed"))
        #expect(places(mac) == [rect(0, 30, 800, 600), safariPlace])
    }

    /// Sleep at any moment, with displays that need a while afterwards.
    @Test(arguments: Array(stride(from: 0, through: 28_000, by: 350)), [true, false])
    func c2_sleepAtAnyMomentLosesNoWindow(_ milliseconds: Int, putBack: Bool) throws {
        mac.at(.milliseconds(milliseconds)) { [mac] in
            let before = mac.displays
            mac.sleep(for: .seconds(500)) {
                // macOS moves a window when its display vanishes. Only windows that parktest moved are its concern.
                for number in mac.movedWindows {
                    let home = mac.windowsByNumber[number].flatMap { mac.displays.showingMost(of: $0.frame) }
                    if home?.id == 3 || home?.id == 4 {
                        mac.windowsByNumber[number]?.frame.origin = CGPoint(x: 100, y: 100)
                    }
                }
                mac.displays.removeAll { $0.id == 3 || $0.id == 4 }
            }
            mac.after(.seconds(3)) {
                let now = Set(mac.displays.map(\.id))
                mac.displays += before.filter { !now.contains($0.id) && $0.id != FakeParkingMac.parkingID }
            }
        }
        _ = try run(.apps(["Notes", "Safari"], putBack: putBack))
        #expect(places(mac) == [notesPlace, safariPlace])
        #expect(Set(mac.displays.map(\.id)) == [1, 2, 3, 4])
        #expect(mac.origins.allSatisfy { Set($0.keys) == [FakeParkingMac.parkingID] })
        #expect(mac.saved == nil)
    }

    @Test(arguments: [ParkingCommand.fightsBack(putBack: false), .reopens(putBack: false)])
    func c2_sleepEndsATrial(_ command: ParkingCommand) throws {
        mac.at(.milliseconds(4000)) { [mac] in mac.sleep(for: .seconds(100)) }
        let report = try run(command)
        #expect(report.lines[0] == "The Mac slept, so the test stopped.")
        #expect(mac.testApp?.end != nil && mac.saved == nil)
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    // MARK: 3

    @Test func c3_saysThatTheParkingDisplayWasDropped() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30)) {
                mac.displays.removeAll { $0.id == FakeParkingMac.parkingID }
                mac.windowsByNumber[1]?.frame.origin = CGPoint(x: 100, y: 100)
                mac.windowsByNumber[3]?.frame.origin = CGPoint(x: 9000, y: 9000)
            }
        }
        let report = try run()
        #expect(report.status == 1 && mac.creations == 1)
        #expect(report.lines[0].hasPrefix("The parking display moved or disappeared"))
        for line in [
            "macOS removed the parking display during sleep. parktest does not create it again.",
            "  Notes from U32J59x: at (100, 100), 800 x 600 points, on PA32QCV",
            "  Safari from LG Ultra HD: at (9000, 9000), 900 x 700 points, on no display",
        ] {
            #expect(report.lines.contains(line))
            #expect(mac.messages.contains { $0.contains(line) })
        }
        #expect(places(mac) == [notesPlace, safariPlace] && mac.saved == nil)
    }

    /// Some displays need longer than others, and ours can be one of them.
    @Test(arguments: [8, 1000])
    func c3_waitsLongerForTheParkingDisplay(_ seconds: Int) throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30)) {
                let parking = mac.displays.filter { $0.id == FakeParkingMac.parkingID }
                mac.displays.removeAll { $0.id == FakeParkingMac.parkingID }
                mac.after(.seconds(seconds)) { mac.displays += parking }
            }
        }
        let isLate = seconds > 15
        let report = try run()
        #expect(report.status == (isLate ? 2 : 0))
        #expect(report.text.contains("macOS removed the parking display during sleep.") == isLate)
        let first = try #require(positionTimes.first { $0 > .seconds(50) })
        #expect(first >= .seconds(isLate ? 105 : 600))
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    /// The same display with another number was not dropped.
    @Test func c3_knowsTheParkingDisplayByItsNumbers() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30)) { mac.change(FakeParkingMac.parkingID) { $0.id = 100 } }
        }
        let report = try run()
        #expect(report.status == 0 && mac.now >= .seconds(600))
        #expect(!report.text.contains("removed the parking display"))
    }

    /// A monitor that came back got the number of the dropped parking display.
    @Test func c3_noticesTheDropIfAMonitorHasItsNumber() throws {
        mac.at(.seconds(60)) { [mac] in
            mac.sleep(for: .seconds(30)) {
                mac.displays.removeAll { $0.id == FakeParkingMac.parkingID }
                mac.change(4) { $0.id = FakeParkingMac.parkingID }
            }
        }
        mac.removes = false
        let report = try run()
        #expect(report.text.contains("macOS removed the parking display during sleep."))
        #expect(!report.text.contains("The parking display is still there."))
        #expect(places(mac) == [notesPlace, safariPlace])
    }

    // MARK: 4 and 5

    @Test func c4_savesEveryWindowBeforeTheFirstMove() throws {
        mac.onSave = { [mac] in
            #expect(mac.actions.isEmpty)
            #expect(SavedWindows(mac.saves[0])?.windows.map(\.frame) == [mac.frame(of: 1), mac.frame(of: 3)].compactMap(\.self))
        }
        _ = try run()
        #expect(mac.saves.count == 1 && mac.saved == nil)
    }

    @Test(arguments: [ParkingCommand.own(putBack: false), .fightsBack(putBack: false), .reopens(putBack: false)])
    func c4_savesTestWindowsToo(_ command: ParkingCommand) throws {
        mac.onSave = { [mac] in #expect(mac.movedWindows.isEmpty && mac.creations == 0) }
        _ = try run(command)
        #expect(mac.saves.count == 1 && mac.saved == nil)
    }

    @Test(arguments: 0..<3)
    func c4_movesNothingIfSavingFails(_ reason: Int) throws {
        switch reason {
        case 0: mac.savesLeft = 0
        case 1: mac.macStart = nil
        default: mac.hidesProcesses = true
        }
        let report = try run()
        #expect(report.status == 2)
        #expect(report.lines[0] == "The positions of the windows could not be saved, so no window was moved.")
        #expect(mac.creations == 0 && mac.movedWindows.isEmpty)
    }

    /// Another program puts a file there before the new one is read back.
    @Test func c4_movesNothingAndKeepsTheOtherFileIfItIsNotTheOneThatWasSaved() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = SavedFolder(path: root.path)
        let (file, other) = (URL(filePath: folder.file), Data("other".utf8))
        func number() throws -> Int? { try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int }
        var written: Int?
        mac.folder = folder
        mac.onSave = {
            try? other.write(to: file, options: .atomic)
            written = try? number()
        }
        let report = try run()
        #expect(report.status == 1 && report.text.contains(String.savedReplaced(folder.file)), "\(report.text)")
        #expect(report.lines[0] == "The positions of the windows could not be saved, so no window was moved.")
        #expect(mac.creations == 0 && mac.movedWindows.isEmpty)
        #expect(try Data(contentsOf: file) == other && written != nil && number() == written)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["parktest-positions.json"])
    }

    @Test func c5_savesOnlyWhatIsNeeded() throws {
        _ = try run()
        let file = try #require(JSONSerialization.jsonObject(with: mac.saves[0]) as? [String: Any])
        #expect(Set(file.keys) == ["version", "command", "time", "macStart", "displays", "windows", "check"])
        let windows = try #require(file["windows"] as? [[String: Any]])
        #expect(Set(windows[0].keys) == ["application", "pid", "processStart", "number", "frame"])
        let displays = try #require(file["displays"] as? [[String: Any]])
        #expect(displays.count == 4 && Set(displays[0].keys) == ["key", "name", "frame"])
    }

    @Test func c4_keepsTheFileIfAWindowIsNotBack() throws {
        mac.at(.seconds(30)) { [mac] in mac.ignoresMoves = [3] }
        let report = try run()
        #expect(report.status == 1 && report.text.contains("Run parktest restore to try again."))
        #expect(try saved(mac).windows.map(\.number) == [3])
        mac.ignoresMoves = []
        #expect(restore(mac).status == 0)
        #expect(mac.frame(of: 3) == safariPlace && mac.saved == nil)
    }

    /// The parking display shifts a monitor, and macOS moves its window. The test stops before it hides one.
    @Test func c4_keepsTheFileForAWindowThatMacOSMoved() throws {
        mac.onCreate = { [mac] in
            mac.move(4, to: CGPoint(x: 3360, y: -1000))
            mac.windowsByNumber[3]?.frame.origin = CGPoint(x: 100, y: 100)
        }
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1079)) }
        let report = try run()
        #expect(mac.movedWindows.isEmpty && report.status == 1)
        #expect(report.text.contains("Not every window returned to its place: Safari."))
        #expect(report.text.contains("Safari from LG Ultra HD: no, it is at (100, 100)"))
        #expect(report.text.contains("Notes from U32J59x: not tested"))
        #expect(try saved(mac).windows.map(\.number) == [3])
        #expect(restore(mac).status == 0)
        #expect(places(mac) == [notesPlace, safariPlace] && mac.saved == nil)
    }

    /// Before there is a parking display, only the owner can have moved a window.
    @Test func c4_forgetsAWindowThatTheOwnerMovedBefore() throws {
        mac.onSave = { [mac] in
            mac.stopWasRequested = true
            mac.windowsByNumber[3]?.frame.origin = CGPoint(x: 3600, y: 300)
        }
        #expect(try run().status == 2)
        #expect(mac.creations == 0 && mac.saved == nil)
    }

    /// The window was not hidden yet, and no display changed.
    @Test func c4_forgetsAWindowThatTheOwnerMovedDuringTheAdding() throws {
        mac.onCreate = { [mac] in
            mac.windowsByNumber[3]?.frame.origin = CGPoint(x: 3600, y: 300)
            mac.stopWasRequested = true
        }
        let report = try run()
        #expect(report.status == 2 && report.text.contains("Safari from LG Ultra HD: not tested"))
        #expect(mac.saved == nil && mac.movedWindows.isEmpty)
    }

    /// macOS moves the window of an unplugged monitor to another one, where it is in view or not.
    @Test(arguments: [true, false])
    func c4_keepsTheFileAfterUnpluggingOnlyForAWindowOutOfReach(_ isInView: Bool) throws {
        mac.onCreate = { [mac] in
            mac.displays.removeAll { $0.id == 4 }
            if isInView { mac.windowsByNumber[3]?.frame.origin = CGPoint(x: 500, y: 400) }
        }
        let report = try run()
        #expect(report.status == 1 && report.text.contains("LG Ultra HD: not connected"))
        #expect(report.text.contains("Not every window returned") == !isInView)
        #expect((mac.saved == nil) == isInView && mac.movedWindows.isEmpty)
    }

    /// A part of the window is on a display that the parking display shifts for good. The window itself stays
    /// where it is, and enough of it is in view to be reached.
    @Test func c4_keepsTheFileIfAPartOfTheWindowLostItsDisplay() throws {
        mac.windowsByNumber[1]?.frame = rect(-200, 100, 500, 400)
        mac.onCreate = { [mac] in mac.move(3, to: CGPoint(x: -2160, y: -3700)) }
        let report = try run()
        #expect(mac.movedWindows.isEmpty && report.text.contains("Not every window returned to its place: Notes."))
        #expect(try saved(mac).windows.map(\.number) == [1])
    }

    /// The same, and another monitor has the same identifier. The shifted one then counts as a new one.
    @Test func c4_keepsTheFileIfALookalikeShiftedAwayFromTheWindow() throws {
        for index in [2, 3] { mac.displays[index].key = "same" }
        mac.windowsByNumber[1]?.frame = rect(-300, 100, 500, 400)
        mac.onCreate = { [mac] in mac.move(3, to: CGPoint(x: -2160, y: -3800)) }
        let report = try run()
        #expect(mac.movedWindows.isEmpty && report.text.contains("Not every window returned to its place: Notes."))
        #expect(try saved(mac).windows.map(\.number) == [1])
    }

    /// Safari freezes before it is asked to hide. The window is in its place, but the request can still be waiting.
    @Test(arguments: [true, false])
    func c4_keepsTheFileIfTheWindowWasNeverAskedBack(_ answersAtTheEnd: Bool) throws {
        mac.onCreate = { [mac] in mac.frozenUntil = [safari.pid: .seconds(1000)] }
        if answersAtTheEnd { mac.onRemove = { [mac] in mac.frozenUntil = [:] } }
        let report = try run()
        #expect(mac.frame(of: 3) == safariPlace && report.status == 1)
        #expect(report.text.contains("Not every window returned to its place: Safari."))
        #expect(report.text.contains("did not answer the request to return it") == answersAtTheEnd)
        #expect(try saved(mac).windows.map(\.number) == [3])
    }

    /// The window goes back, but its application does not list it.
    @Test func c4_keepsTheFileForAnUnreportedWindowInItsPlace() throws {
        mac.at(.seconds(30)) { [mac] in mac.windowsByNumber[1]?.isReported = false }
        let report = try run()
        #expect(mac.frame(of: 1) == notesPlace && report.status == 1)
        #expect(report.text.contains("on another Space, or closed but kept"))
        #expect(try saved(mac).windows.map(\.number) == [1])
    }

    /// The monitor of Safari leaves, and macOS lists no display any more.
    @Test func c4_keepsTheFileIfTheDisplaysAreNotKnownAtTheEnd() throws {
        mac.at(.seconds(30)) { [mac] in
            mac.displays.removeAll { $0.id == 4 }
            mac.cannotListDisplays = true
        }
        let report = try run()
        #expect(report.status == 1 && report.text.contains("Safari from LG Ultra HD: not certain, it is at (3500, 200)"))
        #expect(try saved(mac).windows.map(\.number) == [1, 3])
        mac.cannotListDisplays = false
        _ = restore(mac)
        #expect(places(mac) == [notesPlace, rect(30, 60, 900, 700)] && mac.saved == nil)
    }

    /// Its application lists the window or not, and macOS gives no place for it.
    @Test(arguments: [true, false], [true, false])
    func c4_keepsTheFileIfThePlaceOfAWindowIsNotKnown(_ isReported: Bool, hasNoList: Bool) throws {
        mac.withoutPlaceNorOwner = hasNoList
        mac.at(.seconds(30)) { [mac] in
            mac.windowsByNumber[1]?.isReported = isReported
            mac.withoutPlace = [1]
        }
        let report = try run()
        #expect(report.status == 1 && report.text.contains("Not every window returned to its place: Notes."))
        #expect(!report.text.contains("no, it was closed"))
        #expect(try saved(mac).windows.map(\.number) == [1])
        #expect(restore(mac).status == 1)
        #expect(try saved(mac).windows.map(\.number) == [1])
    }

    @Test func c4_keepsTheFileForAMinimizedWindow() throws {
        mac.at(.seconds(30)) { [mac] in
            mac.windowsByNumber[1]?.kind = .minimized
            mac.ignoresMoves = [1]
        }
        let report = try run()
        #expect(report.status == 1)
        #expect(report.text.contains("Notes from U32J59x: no, it is minimized, or its application is hidden."))
        #expect(!report.text.contains("it was closed."))
        #expect(try saved(mac).windows.map(\.number) == [1])

        #expect(restore(mac).text.contains("Notes: not found. It was not moved, because it is minimized"))
        #expect(try saved(mac).windows.map(\.number) == [1])
        mac.windowsByNumber[1]?.kind = .ordinary
        mac.ignoresMoves = []
        #expect(restore(mac).status == 0)
        #expect(places(mac) == [notesPlace, safariPlace] && mac.saved == nil)
    }

    @Test func c4_deletesTheFileIfTheWindowWasClosed() throws {
        mac.at(.seconds(30)) { [mac] in mac.windowsByNumber[1] = nil }
        let report = try run()
        #expect(report.status == 1 && report.text.contains("Notes from U32J59x: no, it was closed."))
        #expect(mac.saved == nil)
    }

    /// Closed but kept by its application, or on another Space. Quitting always helps.
    @Test func c4_aWindowThatIsNotReportedNeverBlocksForGood() throws {
        mac.at(.seconds(30)) { [mac] in
            mac.windowsByNumber[1]?.isReported = false
            mac.ignoresMoves = [1]
        }
        #expect(try run().text.contains("on another Space, or closed but kept"))
        #expect(try saved(mac).windows.map(\.number) == [1])
        #expect(restore(mac).text.contains("Switch to its Space first, or quit the application"))
        #expect(try saved(mac).windows.map(\.number) == [1])
        mac.processStarts = [notes.pid: Int?.none]
        _ = restore(mac)
        #expect(mac.saved == nil)
    }

    @Test func c4_saysIfTheFileCannotBeDeleted() throws {
        mac.canDelete = false
        let report = try run()
        #expect(report.status == 1 && report.text.contains("Delete this file: /saved/positions.json"))
    }

    // MARK: 6 and 7

    @Test func c6_returnsTheWindowsAfterACrash() throws {
        let crashed = try crash()
        // macOS moved one of them when the parking display went away.
        crashed.windowsByNumber[1]?.frame = rect(10, 40, 500, 400)
        let report = restore(crashed)
        #expect(report.status == 0)
        #expect(places(crashed) == [notesPlace, safariPlace] && crashed.saved == nil)
        #expect(report.lines.contains(
            "  Notes: found at (10, 40), 500 x 400 points, on PA32QCV. Now in its original place, "
                + "at (-2000, 0), 800 x 600 points"))
        #expect(report.lines.contains {
            $0.hasPrefix("  Safari: found at (5082, 1989), 900 x 700 points, on no display. Now in its original place") })
        #expect(report.lines.contains("Every physical display is where it was before the test."))
        #expect(restore(crashed).lines[0].hasPrefix("No positions are saved"))
    }

    /// Seen in UAT at the edge between two displays: 984 points high instead of 930, for two applications.
    @Test(arguments: [
        CGSize(width: 0, height: 54), CGSize(width: 54, height: 0), CGSize(width: 54, height: 54),
    ])
    func c6_returnsAWindowWhoseSizeMacOSIgnoresAtFirst(_ excess: CGSize) throws {
        let crashed = try crash()
        crashed.windowsByNumber[3]?.frame.size.width += excess.width
        crashed.windowsByNumber[3]?.frame.size.height += excess.height
        crashed.ignoredSizes[3] = safariPlace.size
        let report = restore(crashed)
        #expect(places(crashed) == [notesPlace, safariPlace])
        #expect(report.status == 0 && crashed.saved == nil)
    }

    /// The application freezes when the window has the smaller size.
    @Test func c6_keepsAWindowThatDidNotGetItsSizeBack() throws {
        let crashed = try crash()
        crashed.windowsByNumber[3]?.frame.size.height += 54
        crashed.ignoredSizes[3] = safariPlace.size
        let pid = try #require(crashed.windowsByNumber[3]?.pid)
        crashed.onResize = { [crashed] _ in crashed.frozenUntil[pid] = .seconds(100_000) }
        #expect(restore(crashed).status == 1)
        #expect(crashed.frame(of: 3)?.size == CGSize(width: 900, height: 670))
        #expect(try saved(crashed).windows.map(\.number) == [3])
        crashed.onResize = { _ in }
        crashed.frozenUntil = [:]
        #expect(restore(crashed).status == 0)
        #expect(places(crashed) == [notesPlace, safariPlace] && crashed.saved == nil)
    }

    /// The owner does it while the window has the size on the way.
    @Test(arguments: [true, false])
    func c6_asksForNothingMoreAfterTheWindowWasHidden(_ isMinimized: Bool) throws {
        let crashed = try crash()
        crashed.givesPlaceOfMinimized = true
        crashed.windowsByNumber[3]?.frame.size.height += 54
        crashed.ignoredSizes[3] = safariPlace.size
        var requests = 0
        crashed.onResize = { [crashed] _ in
            if isMinimized { crashed.windowsByNumber[3]?.kind = .minimized } else { crashed.applications[1].isHidden = true }
            requests = crashed.actions.count
        }
        let report = restore(crashed)
        #expect(requests > 0 && crashed.actions.count == requests, "\(report.text)")
        #expect(report.status == 1)
        #expect(try saved(crashed).windows.map(\.number) == [3])
    }

    /// The window is at home, and the owner minimizes it between any two looks at it.
    @Test(arguments: 0..<4)
    func c6_asksForNoWindowThatIsMinimizedAtHome(_ look: Int) throws {
        let crashed = try crash()
        crashed.windowsByNumber[3]?.frame = safariPlace
        var looks = 0
        crashed.onLook = { [crashed] number in
            guard number == 3 else { return }
            if looks == look { crashed.windowsByNumber[3]?.kind = .minimized }
            looks += 1
        }
        let report = restore(crashed)
        #expect(looks > look && !crashed.movedWindows.contains(3), "\(report.text)")
        #expect(try saved(crashed).windows.map(\.number) == [3])
    }

    /// Every window but those of the terminal.
    private func crashWithAll() throws -> FakeParkingMac { try crash(.apps(nil, putBack: false, hold: 10)) }

    @Test func c6_oneSilentWindowDoesNotKeepTheOthersOfItsApplication() throws {
        mac.add(2, notes, rect(300, 300, 700, 500))
        let crashed = try crashWithAll()
        crashed.unreadableWindows = [1]
        let report = restore(crashed)
        #expect(crashed.frame(of: 2) == rect(300, 300, 700, 500) && crashed.frame(of: 3) == safariPlace, "\(report.text)")
        #expect(try saved(crashed).windows.map(\.number) == [1])
    }

    @Test func c6_aFrozenApplicationWithManyWindowsIsAskedOnlyOnce() throws {
        for number in 10..<30 { mac.add(number, notes, rect(200, 300, 700, 500)) }
        let crashed = try crashWithAll()
        crashed.frozenUntil = [notes.pid: .seconds(100_000)]
        var isBackAt: Duration?
        crashed.onMove = { [crashed] number in if number == 3 { isBackAt = isBackAt ?? crashed.now } }
        #expect(restore(crashed).status == 1)
        #expect(try #require(isBackAt) < .seconds(20))
        #expect(crashed.now < .seconds(60) && crashed.frame(of: 3) == safariPlace)
        #expect(try saved(crashed).windows.count == 21)
    }

    @Test(.timeLimit(.minutes(10))) func c6_returnsManyWindows() throws {
        for number in 10..<210 {
            mac.add(number, number % 2 == 0 ? notes : safari, rect(Double(number * 5), Double(number), 1400, 1700))
        }
        let before = (10..<210).map { mac.frame(of: $0) }
        let crashed = try crashWithAll()
        #expect((10..<210).map { crashed.frame(of: $0) } != before)
        #expect(restore(crashed).status == 0)
        #expect((10..<210).map { crashed.frame(of: $0) } == before && crashed.saved == nil)
    }

    /// The same if one application with 100 windows does not answer at all. The others do not wait long for it.
    @Test(.timeLimit(.minutes(10))) func c6_returnsManyWindowsBesideAFrozenApplication() throws {
        for number in 10..<210 {
            mac.add(number, number % 2 == 0 ? notes : safari, rect(Double(number * 5), Double(number), 1400, 1700))
        }
        let crashed = try crashWithAll()
        crashed.frozenUntil = [notes.pid: .seconds(100_000)]
        #expect(restore(crashed).status == 1)
        #expect(try saved(crashed).windows.allSatisfy { $0.pid == notes.pid })
        #expect(try saved(crashed).windows.count == 101)
        #expect(crashed.now < .seconds(90))
    }

    /// Its application refuses the right size, but would take smaller ones.
    @Test func c6_makesNoWindowWorseIfItsSizeIsRefused() throws {
        let crashed = try crash()
        crashed.windowsByNumber[3]?.frame.size.width = safariPlace.width - 10
        crashed.refusedSizes[3] = safariPlace.size
        #expect(restore(crashed).status == 1)
        #expect(crashed.frame(of: 3)?.width == safariPlace.width - 10 && crashed.saved != nil)
    }

    /// It is a little too wide, and its application takes any size but the right one.
    @Test func c6_makesALargeWindowNoWorse() throws {
        let crashed = try crash()
        crashed.windowsByNumber[3]?.frame.size.width = safariPlace.width + 2
        crashed.refusedSizes[3] = safariPlace.size
        #expect(restore(crashed).status == 1)
        #expect(abs(crashed.frame(of: 3)!.width - safariPlace.width) <= 2 && crashed.saved != nil)
    }

    /// macOS gives no place for it only once, at any look. It is at home, and the owner drags it a moment later.
    @Test(arguments: 1..<4) func c6_oneMissingPlaceUndoesNoDrag(_ look: Int) throws {
        let crashed = try crash()
        crashed.windowsByNumber[3]?.frame = safariPlace
        var looks = 0
        crashed.onLook = { [crashed] number in
            guard number == 3 else { return }
            crashed.withoutPlace = looks == look ? [3] : []
            if looks == look {
                crashed.after(.milliseconds(200)) {
                    crashed.windowsByNumber[3]?.frame.origin = CGPoint(x: 3600, y: 300)
                    crashed.lastInput = crashed.awake
                }
            }
            looks += 1
        }
        let report = restore(crashed)
        #expect(looks > look && crashed.frame(of: 3)?.minX == 3600 && crashed.saved != nil, "\(report.text)")
    }

    @Test func c6_returnsASmallWindowAcrossTwoDisplays() throws {
        mac.windowsByNumber[1]?.frame = rect(3280, 200, 160, 600)
        let crashed = try crash()
        #expect(restore(crashed).status == 0)
        #expect(crashed.frame(of: 1) == rect(3280, 200, 160, 600) && crashed.saved == nil)
    }

    @Test func c6_leavesAWindowAloneThatIsBackAlready() throws {
        let crashed = try crash()
        crashed.windowsByNumber[1]?.frame = notesPlace
        #expect(restore(crashed).status == 0)
        #expect(crashed.movedWindows == [3])
    }

    @Test func c6_correctsAWindowThatChangesALittleLater() throws {
        let crashed = try crash()
        var moves = 0
        crashed.onMove = { [crashed] number in
            guard number == 3 else { return }
            moves += 1
            if moves == 1 {
                crashed.after(.milliseconds(300)) { crashed.windowsByNumber[3]?.frame = rect(3700, 400, 500, 500) }
            }
        }
        #expect(restore(crashed).status == 0)
        #expect(places(crashed) == [notesPlace, safariPlace] && crashed.saved == nil)
    }

    /// Restore runs while a monitor is still coming back, or before macOS has undone everything.
    @Test(arguments: [3, 8])
    func c6_waitsForAMissingDisplay(_ seconds: Int) throws {
        let crashed = try crash()
        crashed.displays.removeAll { $0.id == 4 }
        crashed.at(.seconds(seconds)) { [crashed] in crashed.displays.append(deskDisplays[3]) }
        #expect(restore(crashed).status == 0)
        #expect(places(crashed) == [notesPlace, safariPlace] && crashed.saved == nil)
    }

    @Test func c6_choosesThePlacesAgainIfTheDisplaysChange() throws {
        let crashed = try crash()
        var isFirst = true
        crashed.onMove = { [crashed] _ in
            guard isFirst else { return }
            isFirst = false
            crashed.sleep(for: .seconds(30)) {
                crashed.displays.removeAll { $0.id == 3 }
                crashed.windowsByNumber[1]?.frame.origin = CGPoint(x: 100, y: 100)
            }
            crashed.after(.seconds(7)) { crashed.displays.append(deskDisplays[2]) }
        }
        #expect(restore(crashed).status == 0)
        #expect(places(crashed) == [notesPlace, safariPlace] && crashed.saved == nil)
    }

    /// The displays need 110 seconds. Then the Mac sleeps during the first move, and a monitor stays away.
    @Test func c6_waitsAgainAfterAnotherSleep() throws {
        let crashed = try crash()
        for second in stride(from: 0, through: 104, by: 2) {
            crashed.at(.seconds(second)) { crashed.move(4, to: CGPoint(x: 3360, y: second % 4 == 0 ? -1079 : 0)) }
        }
        crashed.onMove = { [crashed] _ in
            guard crashed.sleeps == 0 else { return }
            crashed.sleep(for: .seconds(30)) { crashed.displays.removeAll { $0.id == 3 } }
        }
        #expect(restore(crashed).text.contains("U32J59x is not connected"))
        #expect(places(crashed) == [rect(0, 30, 800, 600), safariPlace] && crashed.saved == nil)
    }

    /// The Mac sleeps again while restore still waits.
    @Test func c6_countsTheTwoMinutesFromTheLastWaking() throws {
        let crashed = try crash()
        crashed.displays.removeAll { $0.id == 3 }
        for second in stride(from: 0, through: 110, by: 10) {
            crashed.at(.seconds(second)) { crashed.move(4, to: CGPoint(x: 3360, y: second % 20 == 0 ? 0 : -1079)) }
        }
        crashed.at(.seconds(115)) { crashed.sleep(for: .seconds(30)) }
        #expect(restore(crashed).status == 1)
        #expect(places(crashed) == [rect(0, 30, 800, 600), safariPlace] && crashed.saved == nil)
    }

    @Test func c6_doesNotWaitForeverForNewsOfWaking() throws {
        let crashed = try crash()
        crashed.announceSleep()
        #expect(restore(crashed).status == 2)
        #expect(crashed.now < .seconds(130) && crashed.saved != nil)
    }

    /// Displays that change at every move do not keep it busy for good.
    @Test func c6_endsIfTheDisplaysNeverStop() throws {
        let crashed = try crash()
        var y = 0.0
        crashed.onMove = { _ in
            y += 5
            crashed.move(4, to: CGPoint(x: 3360, y: -1079 + y))
        }
        #expect(restore(crashed).text.contains("The displays kept changing"))
        #expect(crashed.now < .seconds(150) && crashed.saved != nil)
    }

    /// Every window keeps its size, and none goes to a place that was not chosen.
    @Test(arguments: [0, 5000, 5100])
    func c6_keepsTheFileIfTheDisplaysCannotBeListed(_ milliseconds: Int) throws {
        let crashed = try crash()
        crashed.at(.milliseconds(milliseconds)) { [crashed] in crashed.cannotListDisplays = true }
        #expect(restore(crashed).status != 0)
        #expect(try saved(crashed).windows.count == 2)
        #expect(!crashed.actions.contains { if case .size = $0 { true } else { false } })
        #expect(!crashed.actions.contains(.position(1, .zero)) && !crashed.actions.contains(.position(3, .zero)))
    }

    @Test func c6_namesADisplayThatIsSomewhereElse() throws {
        let crashed = try crash()
        crashed.move(4, to: CGPoint(x: 3360, y: -1000))
        let report = restore(crashed)
        #expect(report.status == 1)
        #expect(report.lines.contains("LG Ultra HD is now at (3360, -1000), 1692 x 3008 points. "
            + "Before the test it was at (3360, -1079), 1692 x 3008 points."))
        // It follows its display, as at the end of a test.
        #expect(places(crashed) == [notesPlace, safariPlace.offsetBy(dx: 0, dy: 79)])
        #expect(crashed.saved == nil)
    }

    @Test func c7_usesTheMainDisplayIfTheOldOneIsGone() throws {
        let crashed = try crash()
        crashed.displays.removeAll { $0.id == 4 }
        let report = restore(crashed)
        #expect(places(crashed) == [notesPlace, rect(30, 60, 900, 700)])
        #expect(report.text.contains("LG Ultra HD is not connected. Before the test it was at (3360, -1079)"))
        #expect(report.status == 1 && crashed.saved == nil)
    }

    @Test func c7_fitsALargeWindowOnTheMainDisplay() throws {
        mac.windowsByNumber[3]?.frame = rect(3360, -1000, 1692, 2900)
        let crashed = try crash()
        crashed.displays.removeAll { $0.id == 4 }
        _ = restore(crashed)
        #expect(crashed.frame(of: 3) == rect(30, 30, 1692, 1860))
    }

    /// It was on two displays, and the smaller part of its place is gone.
    @Test func c7_aWindowThatWasOnTwoDisplaysGoesWhollyIntoView() throws {
        mac.windowsByNumber[1]?.frame = rect(-200, 100, 500, 400)
        let crashed = try crash()
        crashed.displays.removeAll { $0.id == 3 }
        _ = restore(crashed)
        #expect(crashed.frame(of: 1) == rect(0, 30, 500, 400) && crashed.saved == nil)
    }

    /// The upper display had the title bar. Beside the main one, it shows as many points of the window, but the
    /// title bar is above both.
    @Test(arguments: [true, false])
    func c7_aWindowWithoutItsTitleBarGoesWhollyIntoView(_ isCrash: Bool) throws {
        let start = rect(600, -200, 600, 600)
        mac.displays = [
            display(1, "Main", rect(0, 0, 1000, 800), main: true), display(2, "Upper", rect(400, -800, 600, 800)),
        ]
        mac.windowsByNumber[1]?.frame = start
        let command = ParkingCommand.apps(["Notes"], putBack: false, hold: 10)
        if isCrash {
            let crashed = try crash(command)
            crashed.move(2, to: CGPoint(x: 1000, y: 0))
            _ = restore(crashed)
            #expect(crashed.frame(of: 1) == rect(0, 30, 600, 600))
        } else {
            mac.at(.seconds(60)) { [mac] in mac.move(2, to: CGPoint(x: 1000, y: 0)) }
            _ = try run(command)
            #expect(mac.frame(of: 1) == rect(0, 30, 600, 600))
        }
    }

    /// Only the left display shows the title bar. After it moved, its menu bar covers that.
    @Test(arguments: [true, false])
    func c7_aTitleBarBehindAMenuBarIsNotInView(_ isCrash: Bool) throws {
        mac.displays = [
            display(1, "Main", rect(0, 0, 1000, 800), main: true), display(2, "Left", rect(-800, -200, 800, 800)),
        ]
        mac.windowsByNumber[1]?.frame = rect(-200, -40, 600, 600)
        let command = ParkingCommand.apps(["Notes"], putBack: false, hold: 10)
        if isCrash {
            let crashed = try crash(command)
            crashed.windowsByNumber[1]?.frame = rect(-200, -40, 600, 600)
            crashed.move(2, to: CGPoint(x: -800, y: -40))
            _ = restore(crashed)
            #expect(crashed.frame(of: 1) == rect(0, 30, 600, 600))
        } else {
            mac.at(.seconds(60)) { [mac] in mac.move(2, to: CGPoint(x: -800, y: -40)) }
            _ = try run(command)
            #expect(mac.frame(of: 1) == rect(0, 30, 600, 600))
        }
    }

    /// AppKit knows only one of two mirrored displays. The other must not hide that the menu bar covers it.
    @Test func c7_aMirrorShowsNoMoreThanItsDisplay() {
        let main = rect(0, 0, 1000, 800)
        let pair = [
            Display(vendor: 1, product: 1, isMain: true, frame: main, usable: rect(0, 30, 1000, 770)),
            Display(vendor: 1, product: 2, isMain: false, frame: main, usable: main),
        ]
        #expect(pair.showAll(of: rect(0, 30, 600, 600)) && !pair.showAll(of: rect(0, 0, 600, 600)))
    }

    @Test func c6_aWindowReturnsToTheEdgeOfTwoDisplays() throws {
        mac.windowsByNumber[1]?.frame = rect(-200, 100, 500, 400)
        let crashed = try crash()
        #expect(restore(crashed).status == 0 && crashed.frame(of: 1) == rect(-200, 100, 500, 400))
    }

    /// macOS gives both portrait displays the same identifier, and one of them is unplugged after the crash.
    @Test(arguments: [3, 4], [true, false])
    func c7_neverTakesALookalikeForTheMissingDisplay(_ missing: UInt32, hasMoved: Bool) throws {
        for index in [2, 3] { mac.displays[index].key = "same" }
        let crashed = try crash()
        crashed.displays.removeAll { $0.id == missing }
        let rest: UInt32 = missing == 3 ? 4 : 3
        if hasMoved { crashed.move(rest, to: CGPoint(x: rest == 3 ? -2160 : 3360, y: 0)) }
        _ = restore(crashed)
        let isLost = [missing == 3 || hasMoved, missing == 4 || hasMoved]
        // On the main display if its own is missing or cannot be recognized for certain.
        #expect(crashed.frame(of: 1) == (isLost[0] ? rect(0, 30, 800, 600) : notesPlace))
        #expect(crashed.frame(of: 3) == (isLost[1] ? rect(30, 60, 900, 700) : safariPlace))
    }

    /// The second display with the identifier is connected after the crash.
    @Test(arguments: [true, false])
    func c7_aNewLookalikeDoesNotReplaceTheFirst(_ isListedFirst: Bool) throws {
        let crashed = try crash()
        var twin = display(5, "LG Ultra HD", rect(5052, -1079, 1692, 3008), scale: 2)
        twin.key = "key 4"
        crashed.displays.insert(twin, at: isListedFirst ? 0 : 4)
        let report = restore(crashed)
        #expect(places(crashed) == [notesPlace, safariPlace] && crashed.saved == nil)
        #expect(report.status == 0 && !report.text.contains("not connected"))
    }

    // MARK: 8

    @Test(arguments: [ParkingCommand.own(putBack: false), .apps(["Notes"], putBack: false), .fightsBack(putBack: false)])
    func c8_refusesUntilTheWindowsAreRestored(_ command: ParkingCommand) throws {
        let crashed = try crash()
        let report = try #require(ParkingTest(command, on: crashed, settings: Settings())).run()
        #expect(report.isRefusal && report.lines[0].contains("Run parktest restore first."))
        #expect(crashed.actions.isEmpty && crashed.saved != nil)
        _ = restore(crashed)
        #expect(try #require(ParkingTest(command, on: crashed, settings: Settings())).run().status == 0)
    }

    @Test(arguments: [ParkingCommand.own(putBack: false, hold: 10), .fightsBack(putBack: false), .reopens(putBack: false)])
    func c8_testWindowsDoNotBlockTheNextTest(_ command: ParkingCommand) throws {
        var crashed: [FakeParkingMac] = []
        mac.at(.seconds(3)) { [mac] in crashed = [mac.afterCrash(), mac.afterCrash()] }
        _ = try run(command)
        try #require(crashed.count == 2 && crashed.allSatisfy { $0.saved != nil })
        #expect(try #require(ParkingTest(both, on: crashed[0], settings: Settings())).run().status == 0)
        let report = restore(crashed[1])
        #expect(report.status == 0 && report.lines[0].contains("nothing to restore"))
        #expect(crashed[1].actions.isEmpty && crashed[1].saved == nil)
    }

    // MARK: 9

    @Test func c9_setsADamagedFileAside() throws {
        let good = try #require(try crash().saved)
        // Without a checksum, as from an earlier version, so that the other rules find the damage.
        let text = try withoutCheck(good)
        let damaged = [
            Data(), Data("{}".utf8), good.prefix(good.count / 2), Data(text.replacing("\"version\" : 2", with: "\"version\" : 2.5").utf8),
            Data(text.replacing("800", with: "-800").utf8), Data(text.replacing("800", with: "1e300").utf8),
        ] + ["-1", "0", "4294967296"].map { Data(text.replacing("\"number\" : 1", with: "\"number\" : \($0)").utf8) }
        for data in damaged {
            let crashed = mac.afterCrash()
            crashed.saved = data
            #expect(try #require(ParkingTest(both, on: crashed, settings: Settings())).run().lines[0].contains("parktest restore"))
            let report = restore(crashed)
            #expect(report.status == 2 && report.lines[0].contains("damaged"))
            #expect(report.lines.contains("No window was moved."))
            #expect(crashed.actions.isEmpty && crashed.saved == nil && crashed.setAside == data)
            #expect(try #require(ParkingTest(both, on: crashed, settings: Settings())).run().status == 0)
        }
    }

    @Test func c9_noticesThatTheMacHasRestarted() throws {
        let crashed = try crash()
        crashed.macStart = FakeParkingMac.nextStart
        let report = restore(crashed)
        #expect(report.status == 2 && report.lines[0].contains("restarted"))
        #expect(crashed.actions.isEmpty && crashed.saved == nil && crashed.setAside != nil)
    }

    @Test func c9_aChangedClockIsNoRestart() throws {
        let crashed = try crash()
        crashed.date = .distantPast
        #expect(restore(crashed).status == 0)
    }

    @Test func c9_saysIfTheFileCannotBeSetAside() throws {
        mac.saved = Data("damaged".utf8)
        mac.canSetAside = false
        let report = restore(mac)
        #expect(report.status == 2 && report.text.contains("could not be set aside") && report.text.contains(mac.savedPath))
    }

    // MARK: 10

    @Test func c10_forgetsAClosedWindow() throws {
        let crashed = try crash()
        crashed.windowsByNumber[1] = nil
        let report = restore(crashed)
        #expect(report.status == 1)
        #expect(report.lines.contains("  Notes: not found. This window no longer exists"))
        #expect(report.lines.contains(
            "Not returned: Notes. If a window is out of reach, run /tools/gather-windows"))
        #expect(crashed.frame(of: 3) == safariPlace && crashed.saved == nil)
    }

    /// The numbers fit, but the process is another one.
    @Test(arguments: [Int?.none, 5])
    func c10_neverMovesAWindowOfAnotherProcess(_ start: Int?) throws {
        let crashed = try crash()
        crashed.processStarts = [notes.pid: start]
        let hidden = crashed.frame(of: 1)
        let report = restore(crashed)
        #expect(crashed.movedWindows == [3] && crashed.frame(of: 1) == hidden)
        #expect(report.text.contains("Not returned: Notes.") && crashed.saved == nil)
    }

    @Test func c10_neverMovesAWindowThatItsApplicationDoesNotList() throws {
        let crashed = try crash()
        crashed.windowsByNumber[1]?.isReported = false
        #expect(restore(crashed).text.contains("does not report it"))
        #expect(crashed.movedWindows == [3])
        #expect(try saved(crashed).windows.map(\.number) == [1])
    }

    /// Its window was closed, and a window of another application has the number now.
    @Test func c10_forgetsAWindowWhoseNumberIsUsedAgain() throws {
        let crashed = try crash()
        crashed.windowsByNumber[1]?.pid = 77
        #expect(restore(crashed).lines.contains("  Notes: not found. This window no longer exists"))
        #expect(crashed.movedWindows == [3] && crashed.saved == nil)
    }

    /// Even if macOS gives the place of such a window.
    @Test(arguments: [true, false])
    func c10_neverMovesAHiddenOrMinimizedWindow(_ isMinimized: Bool) throws {
        let crashed = try crash()
        crashed.givesPlaceOfMinimized = true
        if isMinimized { crashed.windowsByNumber[1]?.kind = .minimized } else { crashed.applications[0].isHidden = true }
        #expect(restore(crashed).text.contains("It was not moved, because it is minimized, or its application is hidden"))
        #expect(crashed.movedWindows == [3])
        #expect(try saved(crashed).windows.map(\.number) == [1])
    }

    /// The owner does it while another window returns.
    @Test(arguments: [true, false])
    func c10_neverMovesAWindowThatWasHiddenMeanwhile(_ isMinimized: Bool) throws {
        let crashed = try crash()
        crashed.givesPlaceOfMinimized = true
        crashed.onMove = { [crashed] _ in
            if isMinimized { crashed.windowsByNumber[3]?.kind = .minimized } else { crashed.applications[1].isHidden = true }
        }
        #expect(restore(crashed).status == 1)
        #expect(crashed.movedWindows == [1])
        #expect(try saved(crashed).windows.map(\.number) == [3])
    }

    /// The first request has moved it, but not to its place, and that is not corrected yet.
    @Test(arguments: [true, false])
    func c10_doesNotCorrectAWindowThatWasHiddenMeanwhile(_ isMinimized: Bool) throws {
        let crashed = try crash()
        crashed.givesPlaceOfMinimized = true
        crashed.windowsByNumber[1]?.frame = rect(10, 40, 500, 400)
        crashed.onMove = { [crashed] number in
            guard number == 1 else { return }
            crashed.windowsByNumber[1]?.frame.origin.x += 40
            crashed.after(.milliseconds(300)) {
                if isMinimized { crashed.windowsByNumber[1]?.kind = .minimized } else { crashed.applications[0].isHidden = true }
            }
        }
        #expect(restore(crashed).text.contains("It may not be in its place, because it is minimized"))
        #expect(crashed.actions.count { if case .position(1, _) = $0 { true } else { false } } == 1)
        #expect(!crashed.actions.contains(.size(1, notesPlace.size)))
        #expect(try saved(crashed).windows.map(\.number) == [1])
    }

    /// `parktest` was killed before it hid the window, and the owner is on another Space now.
    @Test func c10_keepsAnUnreportedWindowInItsPlace() throws {
        let crashed = try crash()
        crashed.windowsByNumber[1]?.frame = notesPlace
        crashed.windowsByNumber[1]?.isReported = false
        let report = restore(crashed)
        #expect(report.status == 1 && report.text.contains("on another Space, or closed but kept. It was not moved."))
        #expect(crashed.movedWindows == [3])
        #expect(try saved(crashed).windows.map(\.number) == [1])
    }

    @Test func c10_keepsAWindowWhoseApplicationDoesNotAnswer() throws {
        let crashed = try crash()
        crashed.frozenUntil = [notes.pid: .seconds(30)]
        let report = restore(crashed)
        #expect(report.status == 1 && report.text.contains("Not returned: Notes."))
        #expect(report.text.contains("Still saved: Notes. Run parktest restore again."))
        #expect(crashed.frame(of: 3) == safariPlace)
        #expect(try saved(crashed).windows.map(\.number) == [1])
        // The owner has moved the other window meanwhile. It is not touched again.
        crashed.windowsByNumber[3]?.frame.origin = CGPoint(x: 3600, y: 300)
        crashed.now = .seconds(31)
        #expect(restore(crashed).status == 0)
        #expect(places(crashed) == [notesPlace, safariPlace.offsetBy(dx: 100, dy: 100)] && crashed.saved == nil)
    }

    @Test func c10_keepsAWindowThatRefusesToMove() throws {
        let crashed = try crash()
        crashed.ignoresMoves = [3]
        #expect(restore(crashed).text.contains("It did not go back, and is at (5082, 1989)"))
        #expect(try saved(crashed).windows.map(\.number) == [3])
    }

    @Test func c10_keepsEverythingIfMacOSDescribesNoProcess() throws {
        let crashed = try crash()
        crashed.hidesProcesses = true
        #expect(restore(crashed).status == 1)
        #expect(crashed.actions.isEmpty)
        #expect(try saved(crashed).windows.count == 2)
    }

    // MARK: A window manager is opened during restore

    @Test func movesNothingIfAWindowManagerIsOpenedDuringTheWait() throws {
        let crashed = try crash()
        let (before, hidden) = (crashed.saved, places(crashed))
        crashed.at(.seconds(1)) { crashed.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM")) }
        let report = restore(crashed)
        #expect(report.isRefusal && report.text.contains("OmniWM is running") && report.text.contains("were kept"), "\(report.text)")
        #expect(crashed.now > .seconds(1) && crashed.actions.isEmpty && crashed.saved == before && places(crashed) == hidden)
    }

    /// After the first request to move a window.
    @Test func movesNoMoreIfAWindowManagerIsOpenedMeanwhile() throws {
        let crashed = try crash()
        let before = crashed.saved
        crashed.onMove = { _ in
            guard crashed.runningWindowManagers.isEmpty else { return }
            // Not in its place yet, so that a correction would follow.
            crashed.windowsByNumber[1]?.frame.origin.x += 40
            crashed.applications.append(app(8, "OmniSpaceWM", id: "works.summitcode.omnispacewm"))
        }
        let report = restore(crashed)
        #expect(report.status == 1 && report.text.contains("OmniSpaceWM was opened during restore"), "\(report.text)")
        #expect(crashed.requestCount == 1 && crashed.movedWindows == [1] && crashed.saved == before)
    }

    /// It can have moved windows, so the saved places are still needed.
    @Test func staysStoppedAfterTheWindowManagerHasQuit() throws {
        let crashed = try crash()
        let before = crashed.saved
        crashed.onMove = { number in
            guard number == 1 else { return }
            crashed.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM"))
            crashed.after(.milliseconds(1)) { crashed.applications.removeAll { $0.pid == 8 } }
        }
        let report = restore(crashed)
        #expect(report.status == 1 && report.text.contains("OmniWM was opened during restore"), "\(report.text)")
        #expect(crashed.runningWindowManagers.isEmpty && crashed.movedWindows == [1] && crashed.saved == before)
    }

    /// A position follows the size at once.
    @Test func asksForNothingAfterAResizeDuringWhichAWindowManagerIsOpened() throws {
        let crashed = try crash()
        crashed.windowsByNumber[1]?.frame = rect(10, 40, 500, 400)
        crashed.onResize = { _ in crashed.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM")) }
        #expect(restore(crashed).status == 1)
        #expect(crashed.actions == [.position(1, notesPlace.origin), .size(1, notesPlace.size)])
    }

    // MARK: 11 and other refusals

    @Test func c11_explainsAMissingPermission() throws {
        let crashed = try crash()
        crashed.isTrusted = false
        let report = restore(crashed)
        #expect(report.isRefusal && report.lines[0].hasPrefix("Warp needs permission to control other applications"))
        #expect(report.lines.contains("The saved positions were kept."))
        #expect(crashed.actions.isEmpty && crashed.saved != nil)
    }

    @Test(arguments: 0..<8)
    func c11_keepsTheFileIfItCannotRun(_ reason: Int) throws {
        let crashed = try crash()
        switch reason {
        case 0: crashed.lockResult = .busy
        case 1: crashed.canNumberWindows = false
        case 2: crashed.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM"))
        case 7: crashed.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM.dev"))
        case 6: crashed.applications.append(app(8, "OmniSpaceWM", id: "works.summitcode.omnispacewm"))
        case 3: crashed.givesList = false
        case 4: crashed.cannotListDisplays = true
        default: crashed.macStart = nil
        }
        let before = crashed.saved
        let report = restore(crashed)
        #expect(report.isRefusal && report.text.contains("No window was moved."))
        #expect(crashed.actions.isEmpty && crashed.saved == before && crashed.setAside == nil)
        #expect(report.text.contains("OmniWM is running") == [2, 7].contains(reason) && report.text.contains("OmniSpaceWM is running") == (reason == 6))
    }
}
