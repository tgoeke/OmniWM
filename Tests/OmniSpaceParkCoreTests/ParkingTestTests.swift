import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// The numbers are those of the acceptance criteria in story S1.04. No display is created.
@MainActor
@Suite struct ParkingTestTests {
    private let mac = FakeParkingMac()
    private let place = [FakeParkingMac.parkingID: parkingCorner]

    /// Every run must create one display at most, and return the windows before it goes away.
    private func run(_ command: ParkingCommand = .own(putBack: false)) throws -> ParkingReport {
        let report = try #require(ParkingTest(command, on: mac, settings: Settings())).run()
        #expect(mac.creations <= 1)
        #expect(mac.actions.count { $0 == .remove } == mac.creations)
        if let removal = mac.actions.firstIndex(of: .remove) {
            #expect(mac.stranded.isEmpty)
            #expect(mac.actions[removal...].allSatisfy {
                switch $0 {
                case .remove, .origins, .closeWindows: true
                // macOS can move a window when the display goes, and it is then returned again.
                case .position(_, let point): point.x < parkingCorner.x
                case .size: true
                default: false
                }
            })
        }
        return report
    }

    private func runApps(_ names: String..., putBack: Bool = false) throws -> ParkingReport {
        try run(.apps(names, putBack: putBack))
    }

    private func addAppWindows() {
        mac.add(1, notes, rect(-2000, 0, 800, 600))
        mac.add(2, notes, rect(300, 300, 700, 500))
        mac.add(3, safari, rect(3500, 200, 900, 700))
    }

    private var physicalOrigins: [UInt32: CGPoint] {
        Dictionary(uniqueKeysWithValues: deskDisplays.map { ($0.id, $0.frame.origin) })
    }

    // MARK: 1 and 2

    @Test func c1_planListsTheDisplaysAndChangesNothing() {
        let report = ParkingReport.plan(on: mac)
        #expect(report.status == 0)
        #expect(report.lines == [
            "Physical displays:",
            "  PA32QCV (main): at (0, 0), 3360 x 1890 points, scale 2x, 60 Hz",
            "  TYPE-C: at (0, -1890), 3360 x 1890 points, scale 2x, 60 Hz",
            "  U32J59x: at (-2160, -1890), 2160 x 3840 points, scale 1x, 60 Hz",
            "  LG Ultra HD: at (3360, -1079), 1692 x 3008 points, scale 2x, 60 Hz",
            "The parking display would go at (5052, 1929), 1920 x 3900 points. It would touch only the bottom "
                + "right corner of LG Ultra HD.",
            "Nothing was created or changed.",
        ])
        #expect(mac.actions.isEmpty)
    }

    @Test func c2_saysSoWithoutAPlace() throws {
        mac.displays = []
        #expect(ParkingReport.plan(on: mac).status == 2)
        #expect(try run().lines.contains(.noPlace))
        #expect(mac.actions.isEmpty)
    }

    @Test func c2_stopsIfMacOSChoosesAnotherPlace() throws {
        mac.placing = { _, _ in [FakeParkingMac.parkingID: CGPoint(x: 5052, y: 849)] }
        let report = try run()
        #expect(report.status == 2)
        #expect(report.text.contains("somewhere else, at (5052, 849)"))
        #expect(mac.movedWindows.isEmpty)
    }

    @Test func c2_readsThePlaceAgainAfterAPutBack() throws {
        mac.placing = { [mac] attempt, origins in
            if attempt == 1 { mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
            var origins = origins
            if attempt == 2 { origins[FakeParkingMac.parkingID] = CGPoint(x: 5052, y: 849) }
            return origins
        }
        #expect(try run(.own(putBack: true)).text.contains("somewhere else, at (5052, 849)"))
        #expect(mac.movedWindows.isEmpty)
    }

    /// macOS gives the ID of the parking display to a monitor right before the first or the second placing. Every key and
    /// place stays the same. The monitor must not go to the parking place.
    @Test(arguments: [1, 2], ["other ID", "other serial number", "twin", "not listed"])
    func c2_neverPlacesAMonitorWithTheOldID(_ placing: Int, _ change: String) throws {
        /// `last` is the last look before the placing. Gives the number of looks until then.
        func run(_ mac: FakeParkingMac, last: Int?) throws -> Int {
            var (looks, before) = (0, 0)
            mac.placing = { attempt, origins in
                if attempt == placing { before = looks }
                if attempt == 1, placing == 2 { mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
                return attempt == 1 ? origins.filter { $0.key != 4 } : origins
            }
            mac.onReadings = {
                looks += 1
                guard looks == last else { return }
                switch change {
                case "other ID":
                    mac.change(FakeParkingMac.parkingID) { $0.id = 100 }
                    mac.change(4) { $0.id = FakeParkingMac.parkingID }
                case "other serial number": mac.change(FakeParkingMac.parkingID) { $0.serial += 1 }
                case "twin":
                    guard var twin = mac.displays.first(where: \.hasParkingNumbers) else { return }
                    (twin.id, twin.key) = (100, "twin")
                    mac.displays.insert(twin, at: 0)
                default: mac.cannotListDisplays = true
                }
            }
            _ = try #require(ParkingTest(.own(putBack: true), on: mac, settings: Settings())).run()
            return before
        }
        let last = try run(FakeParkingMac(), last: nil)
        try #require(last > 1)
        _ = try run(mac, last: last)
        let parkingIDs = mac.origins.flatMap { $0.filter { $0.value == parkingCorner }.map(\.key) }
        #expect(parkingIDs == Array(repeating: FakeParkingMac.parkingID, count: placing - 1) + (change == "other ID" ? [100] : []))
        #expect(mac.displays.first { $0.name == "LG Ultra HD" }?.frame.origin != parkingCorner)
        #expect(change == "other ID" || mac.movedWindows.isEmpty)
    }

    /// It is in its place, but it is not certain any more that it is ours.
    @Test(arguments: [true, false]) func c2_hidesNothingOnADoubtfulDisplay(_ isTwin: Bool) throws {
        var isChanged = false
        mac.onReadings = { [mac] in
            guard !isChanged, !mac.origins.isEmpty else { return }
            isChanged = true
            guard isTwin, var twin = mac.displays.first(where: \.hasParkingNumbers) else {
                return mac.change(FakeParkingMac.parkingID) { $0.serial += 1 }
            }
            (twin.id, twin.key) = (100, "twin")
            mac.displays.insert(twin, at: 0)
        }
        let report = try run()
        #expect(report.status == 2 && report.text.contains("The parking display moved or disappeared"), "\(report.text)")
        #expect(mac.movedWindows.isEmpty && mac.origins.count == 1)
    }

    /// While the first window is measured, before the second one is hidden.
    @Test(arguments: [true, false]) func c2_hidesNoWindowAfterTheDisplayHasGone(_ isMoved: Bool) throws {
        var looksLater = 0
        mac.onLook = { [mac] number in
            guard number == 500, looksLater < 2, mac.actions.contains(where: { if case .position(500, _) = $0 { true } else { false } })
            else { return }
            // The first look waits for the window to arrive, and the second one measures it.
            looksLater += 1
            guard looksLater == 2 else { return }
            if isMoved { mac.move(FakeParkingMac.parkingID, to: CGPoint(x: 5052, y: 0)) } else { mac.unplug(FakeParkingMac.parkingID) }
        }
        let report = try #require(ParkingTest(.own(putBack: false), on: mac, settings: Settings())).run()
        #expect(looksLater == 2 && report.text.contains("The parking display moved or disappeared"), "\(report.text)")
        #expect(mac.movedWindows == [500])
    }

    /// macOS moves the window when the parking display goes. During its return somebody clicks, so its size is not
    /// corrected, and nothing waits for that.
    @Test func c7_waitsForNoCorrectionThatItDidNotAskFor() throws {
        func end(_ json: String) throws -> Duration {
            let (mac, edge) = (FakeParkingMac(), rect(-2301, 624, 1680, 930))
            mac.add(1, notes, edge)
            mac.onRemove = {
                mac.windowsByNumber[1]?.frame = rect(-2160, 624, 1900, 1100)
                mac.onMove = { _ in mac.lastInput = mac.awake }
            }
            _ = try #require(ParkingTest(.apps(nil, putBack: false), on: mac, settings: try Settings(json: Data(json.utf8)))).run()
            #expect(mac.actions.suffix(3) == [.remove, .position(1, edge.origin), .closeWindows] && mac.lastInput != nil)
            return mac.now
        }
        #expect(try end(#"{ "parking.windowArrives": 9 }"#) == end("{}"))
    }

    @Test func c2_stopsIfTheParkingDisplayIsAMirror() throws {
        mac.createdDisplay?.state.isMirror = true
        let report = try run()
        #expect(report.status == 2 && report.lines[0].contains("a mirror"))
        #expect(mac.movedWindows.isEmpty)
    }

    /// The menu bar would push a window down from the very corner.
    @Test func c3_leavesRoomForAMenuBarOfUnknownHeight() throws {
        addAppWindows()
        mac.unknownToAppKit = [FakeParkingMac.parkingID]
        #expect(try runApps("Notes").status == 0)
        #expect(mac.actions.contains(.position(1, CGPoint(x: 5052, y: 1979))))
    }

    // MARK: 3 and 4

    @Test func c3_hidesAndReturnsOneWindowFromEachDisplay() throws {
        let report = try run()
        #expect(report.status == 0)
        #expect(mac.movedWindows == [500, 501, 502, 503])
        #expect(mac.origins == [place])
        #expect(mac.now >= .seconds(20))
        #expect(mac.actions.first == .openWindows && mac.actions.last == .closeWindows)
        let original = try #require(mac.actions.compactMap { action -> CGPoint? in
            if case .position(500, let point) = action { point } else { nil }
        }.last)
        #expect(mac.frame(of: 500)?.origin == original)
        for name in deskDisplays.map(\.name) {
            #expect(report.lines.contains { $0.hasPrefix("  Test window from \(name): yes, within 1 point") })
            #expect(report.lines.contains { $0.hasPrefix("  Test window from \(name): yes, at") })
            #expect(report.lines.contains("  \(name): yes"))
        }
    }

    @Test func c3_needsNoAccessibilityForItsOwnWindows() throws {
        mac.isTrusted = false
        mac.canNumberWindows = false
        #expect(try run().status == 0)
    }

    @Test func c3_stopsIfATestWindowDoesNotOpenOnItsDisplay() throws {
        mac.at(.milliseconds(100)) { [mac] in mac.windowsByNumber[502]?.frame.origin = .zero }
        let report = try run()
        #expect(report.text.contains("macOS did not open a test window on U32J59x."))
        #expect(mac.creations == 0 && mac.actions.last == .closeWindows)
    }

    @Test func c4_hidesTheFrontWindowOfEachApplication() throws {
        addAppWindows()
        mac.frozenUntil = [3: .seconds(1000)]
        let report = try runApps("notes", "Safari")
        #expect(report.status == 0)
        #expect(mac.movedWindows == [1, 3])
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600) && mac.frame(of: 3) == rect(3500, 200, 900, 700))
        #expect(report.text.contains("Notes from U32J59x: yes, at (-2000, 0), 800 x 600 points. At the start: "
            + "at (-2000, 0), 800 x 600 points, scale 1x"))
    }

    @Test func c4_correctsTheSizeAfterAChangeOfScale() throws {
        addAppWindows()
        var moves = 0
        mac.onMove = { [mac] number in
            moves += 1
            if moves == 1 { mac.windowsByNumber[number]?.frame.size = CGSize(width: 400, height: 300) }
        }
        let report = try runApps("Notes")
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
        // Seen while it was hidden, so it is said.
        #expect(report.status == 1 && report.text.contains(
            "no, within 1 point of its place, its size changed from 800 x 600 points to 400 x 300 points"), "\(report.text)")
    }

    @Test func c4_correctsAWindowThatChangesALittleLater() throws {
        addAppWindows()
        var moves = 0
        mac.onMove = { [mac] number in
            moves += 1
            if moves == 2 {
                mac.after(.milliseconds(300)) { mac.windowsByNumber[number]?.frame.size.width = 500 }
            }
        }
        let report = try runApps("Notes")
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600) && mac.saved == nil)
        // It is right again, but its size did change because of the test.
        #expect(report.status == 1 && report.text.contains("On the way back, its size was 500 x 600 points"), "\(report.text)")
    }

    @Test func c4_measuresAWindowThatDoesNotStayHidden() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.windowsByNumber[1]?.frame.origin = CGPoint(x: 5000, y: 1000) }
        let report = try runApps("Notes")
        #expect(report.status == 1)
        #expect(report.text.contains("Notes from U32J59x: no, up to 959 points from its place, "
            + "a part of it was on LG Ultra HD"))
    }

    // MARK: 5

    @Test func c5_namesEveryApplicationThatIsNotOpen() throws {
        addAppWindows()
        let report = try runApps("Mail", "Notes", "com.example.none")
        #expect(report.status == 2 && report.isRefusal)
        #expect(report.lines == [
            "Mail is not open.", "com.example.none is not open.", "Open applications: Notes, Safari.",
            "No window was moved and no display was created.",
        ])
        #expect(mac.actions.isEmpty)
    }

    @Test(arguments: [AppWindow.Kind.minimized, .fullscreen, .other])
    func c5_needsAnOrdinaryWindow(_ kind: AppWindow.Kind) throws {
        mac.add(1, notes, inView, kind: kind)
        #expect(try runApps("Notes").lines.first == "Notes has no ordinary window in view.")
        #expect(mac.actions.isEmpty)
    }

    @Test func c5_needsAWindowInView() throws {
        mac.add(1, notes, inView, listed: false)
        mac.add(3, safari, lost)
        let report = try runApps("Notes", "Safari")
        #expect(report.lines.prefix(2) == [
            "Notes has no ordinary window in view.", "Safari has no ordinary window in view.",
        ])
        #expect(mac.actions.isEmpty)
    }

    @Test func c5_namesAnApplicationThatDoesNotAnswer() throws {
        addAppWindows()
        mac.frozenUntil = [1: .seconds(100)]
        #expect(try runApps("Notes", "Safari").lines.first == "Notes did not answer.")
        #expect(mac.actions.isEmpty)
    }

    @Test func c5_doesNotGuessBetweenApplications() throws {
        mac.applications = [app(1, "Editor", id: "a.editor"), app(2, "Editor", id: "b.editor"), app(3, "Tool", id: "c.tool"),
            app(4, "Tool", id: "c.tool")]
        mac.add(1, mac.applications[0], inView)
        let report = try runApps("editor", "c.tool")
        #expect(report.lines.prefix(2) == [
            "editor could be more than one application. Use one of these: a.editor, b.editor.",
            "c.tool is open 2 times. Quit all but one.",
        ])
        #expect(try runApps("A.Editor").status == 0)
    }

    @Test func c5_prefersAnApplicationInTheDockAndTakesEachOnce() throws {
        mac.applications = [app(9, "Notes", id: "helper", background: true), app(1, "Notes", id: "com.apple.Notes")]
        addAppWindows()
        #expect(try runApps("Notes", "com.apple.notes").status == 0)
        #expect(mac.movedWindows == [1])
    }

    // MARK: 6 to 8

    @Test func c6_stopsWhenAddingTheDisplayMovesAnother() throws {
        mac.onCreate = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        mac.onRemove = { [mac] in mac.after(.milliseconds(500)) { mac.move(4, to: CGPoint(x: 3360, y: -1079)) } }
        let report = try run()
        #expect(report.status == 1)
        #expect(mac.movedWindows.isEmpty && mac.origins.isEmpty)
        #expect(report.lines[0].hasPrefix("macOS moved a physical display"))
        #expect(report.lines[1].contains("went back") && report.lines[1].contains("--put-back"))
        #expect(report.text.contains("LG Ultra HD: no, moved by 0 across and 79 down while the parking display was "
            + "added, for 1.5 seconds, then it went back by itself"))
    }

    @Test func c6_stopsWhenPlacingTheDisplayMovesAnother() throws {
        mac.placing = { [mac] _, origins in
            mac.move(3, to: CGPoint(x: -2160, y: 0))
            return origins
        }
        let report = try run()
        #expect(report.status == 1 && mac.movedWindows.isEmpty && mac.origins == [place])
        #expect(report.lines[0] == "The physical displays are NOT the same as at the start:")
        #expect(report.lines[1].contains("U32J59x: at (-2160, 0)"))
        #expect(report.lines[2].contains("At the start: at (-2160, -1890), 2160 x 3840 points, scale 1x, 60 Hz"))
        #expect(report.text.contains("Correct the display settings in System Settings"))
        #expect(report.text.contains("run the test again with --put-back"))
        #expect(report.text.contains("it has not gone back"))
    }

    @Test func c6_noticesAShortMove() throws {
        mac.onCreate = { [mac] in
            mac.move(4, to: .zero)
            mac.after(.milliseconds(20)) { mac.move(4, to: CGPoint(x: 3360, y: -1079)) }
        }
        #expect(try run().status == 1)
        #expect(mac.movedWindows.isEmpty)
    }

    @Test func c7_putsDisplaysBackInTheSameStepAsThePlacing() throws {
        mac.onCreate = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        let report = try run(.own(putBack: true))
        #expect(mac.origins == [physicalOrigins.merging(place) { $1 }])
        #expect(mac.movedWindows.count == 4)
        #expect(report.status == 1)
        #expect(report.text.contains("then it was put back"))
        #expect(report.text.contains("All physical displays are the same as at the start"))
    }

    @Test func c7_putsDisplaysBackAfterThePlacingAndTheRemoval() throws {
        mac.placing = { [mac] attempt, origins in
            if attempt == 1 { mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
            return origins
        }
        mac.onRemove = { [mac] in mac.move(2, to: CGPoint(x: 10, y: -1890)) }
        let report = try run(.own(putBack: true))
        #expect(mac.origins == [place, physicalOrigins.merging(place) { $1 }, physicalOrigins])
        #expect(mac.displays == deskDisplays)
        #expect(report.text.contains("while the parking display was removed"))
    }

    @Test func c7_givesUpAfterOneTry() throws {
        mac.placing = { [mac] _, origins in
            mac.move(4, to: CGPoint(x: 3360, y: -1000))
            return origins.filter { $0.key == FakeParkingMac.parkingID }
        }
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1079)) }
        let report = try run(.own(putBack: true))
        #expect(mac.origins.count == 2)
        #expect(mac.movedWindows.isEmpty)
        #expect(report.lines.prefix(2) == [
            "A physical display could not be returned to its place, so the test stopped.",
            "Every display is back where it was.",
        ])
        #expect(report.text.contains("then it went back by itself"))
        #expect(!report.text.contains("put back") && !report.text.contains("put-back"))
    }

    /// After a failed put-back, somebody else may be moving the display.
    @Test func c7_doesNotTryAgainDuringTheRemoval() throws {
        mac.placing = { [mac] _, origins in
            mac.move(4, to: CGPoint(x: 3360, y: -1000))
            return origins.filter { $0.key == FakeParkingMac.parkingID }
        }
        _ = try run(.own(putBack: true))
        #expect(mac.origins.count == 2)
    }

    /// The owner moves a display while the parking display is added, placed or removed. macOS does not say
    /// who did it, but it says that the mouse was used.
    @Test(arguments: [DisplayStep.adding, .placing, .removing])
    func c7_neverUndoesAMoveDuringAStepIfTheMouseWasUsed(_ step: DisplayStep) throws {
        let chosen = CGPoint(x: 3360, y: -500)
        let move = { [mac] in mac.after(.milliseconds(300)) { mac.moveByHand(4, to: chosen) } }
        switch step {
        case .adding: mac.onCreate = move
        case .placing: mac.placing = { attempt, origins in
            if attempt == 1 { move() }
            return origins
        }
        default: mac.onRemove = move
        }
        let report = try run(.own(putBack: true))
        #expect(mac.displays.first { $0.id == 4 }?.frame.origin == chosen)
        #expect(mac.origins.allSatisfy { Set($0.keys) == [FakeParkingMac.parkingID] })
        #expect(report.status == 1 && report.lines[0].contains("NOT the same"))
        #expect(report.text.contains("while the mouse or the keyboard was used") == (step != .removing))
    }

    /// The owner drags a display while the parking display settles or is placed, and `parktest` is stopped before
    /// it has judged the change.
    @Test(arguments: [true, false])
    func c7_neverUndoesAMoveAfterAStopDuringTheAdding(_ isPlacing: Bool) throws {
        let chosen = CGPoint(x: 3360, y: -500)
        let interrupt = { [mac] in
            mac.after(.milliseconds(300)) { mac.moveByHand(4, to: chosen) }
            mac.after(.milliseconds(500)) { mac.stopWasRequested = true }
        }
        if isPlacing {
            mac.placing = { _, origins in
                interrupt()
                return origins
            }
        } else { mac.onCreate = interrupt }
        #expect(try run(.own(putBack: true)).text.contains("The test was stopped early."))
        #expect(mac.displays.first { $0.id == 4 }?.frame.origin == chosen)
        #expect(mac.origins.allSatisfy { Set($0.keys) == [FakeParkingMac.parkingID] })
    }

    /// The first request also contained the displays to put back.
    @Test func c7_doesNotTryAgainAfterARefusedPlacing() throws {
        mac.onCreate = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        mac.placing = { _, _ in nil }
        #expect(try run(.own(putBack: true)).status == 1)
        #expect(mac.origins.count == 1)
    }

    /// The key that started the command, or Ctrl-C before the windows returned.
    @Test func c7_inputBeforeTheStepDoesNotCount() throws {
        mac.lastInput = .zero
        mac.at(.seconds(10)) { [mac] in (mac.lastInput, mac.stopWasRequested) = (mac.awake, true) }
        mac.onCreate = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        mac.onRemove = { [mac] in mac.move(2, to: CGPoint(x: 10, y: -1890)) }
        _ = try run(.own(putBack: true))
        #expect(mac.origins.count == 2 && mac.displays == deskDisplays)
    }

    // MARK: 7, with two displays that have the same identifier

    /// Displays 3 and 4 look the same to macOS.
    private func addLookalikes() {
        for index in mac.displays.indices where mac.displays[index].id >= 3 { mac.displays[index].key = "same" }
    }

    @Test func c7_neverPutsALookalikeBack() throws {
        addLookalikes()
        mac.onCreate = { [mac] in
            // macOS lists them in another order too.
            mac.displays.swapAt(2, 3)
            mac.move(4, to: CGPoint(x: 3360, y: -1000))
        }
        let report = try run(.own(putBack: true))
        #expect(mac.origins.isEmpty && mac.movedWindows.isEmpty && report.status == 1)
    }

    @Test func c10_everyLookalikeHasItsOwnKey() {
        let shown = [
            display(1, "A", rect(0, 0, 100, 100)), display(2, "B", rect(0, 0, 100, 100), mirror: true),
            display(3, "C", rect(100, 0, 100, 100)), display(4, "D", rect(200, 0, 100, 100)),
        ].map { display in
            var display = display
            if display.id < 4 { display.key = "same" }
            return display
        }
        let apart = shown.tellingApart(shown.sharedKeys)
        #expect(Set(apart.map(\.key)).count == 4 && apart[3].key == "key 4")
        #expect(apart.map(\.key.sharedKey) == ["same", "same", "same", nil])
    }

    /// Both mirror the main display, so they are at the same place too.
    @Test(arguments: [5, 6] as [UInt32])
    func c8_noticesThatOneOfTwoMirrorsLeaves(_ leaving: UInt32) throws {
        for id: UInt32 in [5, 6] {
            var mirror = display(id, "Projector", rect(0, 0, 3360, 1890), mirror: true)
            mirror.key = "same"
            mac.displays.append(mirror)
        }
        mac.at(.seconds(10)) { [mac] in mac.displays.removeAll { $0.id == leaving } }
        let report = try run()
        #expect(report.status == 1 && report.text.contains("Projector: not connected"))
    }

    @Test func c10_anotherOrderOfLookalikesIsNoChange() throws {
        addLookalikes()
        mac.at(.seconds(10)) { [mac] in mac.displays.swapAt(2, 3) }
        #expect(try run().status == 0)
    }

    /// The other one stays where it is, and must not get the window.
    @Test func c10_aLookalikeDoesNotGetTheWindow() throws {
        addAppWindows()
        addLookalikes()
        mac.at(.seconds(10)) { [mac] in mac.displays.removeAll { $0.id == 3 } }
        _ = try runApps("Notes", "Safari")
        #expect(mac.frame(of: 1) == rect(0, 30, 800, 600) && mac.frame(of: 3) == rect(3500, 200, 900, 700))
    }

    /// Connects a display with the identifier of the LG Ultra HD to its right, and lists it first.
    private func connectTwin() {
        var twin = display(5, "LG Ultra HD", rect(5052, -1079, 1692, 3008), scale: 2)
        twin.key = "key 4"
        mac.displays.insert(twin, at: 0)
    }

    @Test func c10_aNewLookalikeDoesNotReplaceTheFirst() throws {
        addAppWindows()
        mac.at(.seconds(10)) { connectTwin() }
        let report = try runApps("Safari")
        #expect(mac.frame(of: 3) == rect(3500, 200, 900, 700) && mac.saved == nil)
        #expect(!report.text.contains("LG Ultra HD: not connected"))
        #expect(report.lines.count { $0 == "  LG Ultra HD: was not connected at the start" } == 1)
        #expect(report.lines.contains("  LG Ultra HD: yes"))
    }

    /// The owner had moved the first one, so its window follows it.
    @Test func c10_aNewLookalikeDoesNotReplaceTheFirstInItsNewPlace() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in
            mac.move(4, to: CGPoint(x: 3360, y: -1000))
            mac.after(.milliseconds(100)) { connectTwin() }
        }
        _ = try runApps("Safari")
        #expect(mac.frame(of: 3) == rect(3500, 279, 900, 700))
    }

    /// For a moment only, as could happen after waking.
    @Test func c10_aDisplayThatIsListedTwiceKeepsItsWindow() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in
            mac.sleep(for: .seconds(60)) { mac.displays.append(mac.displays[3]) }
            mac.after(.seconds(1)) { mac.displays.remove(at: mac.displays.lastIndex { $0.id == 4 }!) }
        }
        #expect(try runApps("Safari").status == 0)
        #expect(mac.frame(of: 3) == rect(3500, 200, 900, 700))
    }

    @Test func c7_neverMovesAMirror() throws {
        mac.displays.append(display(5, "Projector", rect(0, 0, 3360, 1890), mirror: true))
        mac.onCreate = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        _ = try run(.own(putBack: true))
        #expect(mac.origins.first?[5] == nil && mac.origins.first?[4] != nil)
    }

    @Test func c7_leavesAChangeOfTheOwnerAlone() throws {
        let moved = CGPoint(x: 3360, y: -500)
        mac.at(.seconds(10)) { [mac] in mac.move(4, to: moved) }
        let report = try run(.own(putBack: true))
        #expect(mac.origins == [place])
        #expect(mac.displays.first { $0.id == 4 }?.frame.origin == moved)
        #expect(report.status == 1)
        #expect(report.lines[0].contains("NOT the same"))
        #expect(report.text.contains("parktest did not undo this. If you did not make the change yourself"))
    }

    /// The second move comes before, just after or well after the removal has started.
    @Test(arguments: [300, 900, 1500, 1800, 2200])
    func c7_neverUndoesTheSecondHalfOfAChange(_ milliseconds: Int) throws {
        let chosen = CGPoint(x: 3360, y: -700)
        mac.at(.seconds(10)) { [mac] in
            mac.move(4, to: CGPoint(x: 3360, y: -500))
            mac.after(.milliseconds(milliseconds)) { mac.move(4, to: chosen) }
        }
        _ = try run(.own(putBack: true))
        #expect(mac.origins == [place])
        #expect(mac.displays.first { $0.id == 4 }?.frame.origin == chosen)
    }

    @Test func c7_leavesADisplayAloneThatGoesBackAfterALateShift() throws {
        mac.at(.seconds(10)) { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1079)) }
        let report = try run(.own(putBack: true))
        #expect(mac.origins == [place] && mac.displays == deskDisplays)
        #expect(report.text.contains("then it went back by itself"))
        #expect(report.text.contains("All physical displays are the same as at the start"))
    }

    @Test func c7_doesNotClaimAPutBackThatMacOSRefused() throws {
        mac.onCreate = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        mac.placing = { _, _ in nil }
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1079)) }
        let report = try run(.own(putBack: true))
        #expect(report.text.contains("then it went back by itself"))
        #expect(!report.text.contains("put back") && !report.text.contains("put-back"))
    }

    /// macOS does not change a resolution or connect a display because of ours.
    @Test(arguments: [true, false])
    func c7_leavesOtherChangesAloneWhileAdding(_ isConnected: Bool) throws {
        mac.onCreate = { [mac] in
            mac.move(3, to: .zero)
            if isConnected { mac.displays.append(display(7, "iPad", rect(0, 1890, 1000, 700))) }
            else { mac.change(1) { $0.state.pixels = CGSize(width: 1920, height: 1080) } }
        }
        let report = try run(.own(putBack: true))
        #expect(mac.origins.isEmpty && mac.movedWindows.isEmpty)
        #expect(report.status == 1)
        #expect(report.text.contains("was connected, disconnected or changed"))
        #expect(report.text.contains("This may be a result of the parking display. Correct the display settings"))
        #expect(!report.text.contains("did not undo"))
    }

    @Test func c8_givesTheAdviceWhenTheRemovalMovesADisplayAfterAnotherChange() throws {
        mac.at(.seconds(10)) { [mac] in mac.displays.append(display(7, "iPad", rect(0, 1890, 1000, 700))) }
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1000)) }
        #expect(try run().text.contains("This may be a result of the parking display. Correct the display settings"))
    }

    @Test func c8_noticesAFurtherMoveOfAChangedDisplayDuringTheRemoval() throws {
        mac.at(.seconds(10)) { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -500)) }
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -400)) }
        let report = try run()
        #expect(report.text.contains(
            "while parktest was changing no display and again while the parking display was removed"))
        #expect(report.text.contains("This may be a result of the parking display."))
    }

    /// Only the reading failed. The display did not change.
    @Test(arguments: [true, false])
    func c8_aFailedReadingIsNotAChange(_ isWhileAdding: Bool) throws {
        let fail = { [mac] in
            mac.hideMode(4)
            mac.after(.milliseconds(200)) {
                mac.cannotListDisplays = true
                mac.displays = mac.displays.map { shown in deskDisplays.first { $0.id == shown.id } ?? shown }
            }
            mac.after(.milliseconds(400)) { mac.cannotListDisplays = false }
        }
        if isWhileAdding { mac.onCreate = fail } else { mac.at(.seconds(10), fail) }
        let report = try run()
        #expect(report.status == 0)
        #expect(mac.movedWindows.count == 4)
    }

    /// Right after the placing, a display leaves, and macOS lists no display for a while or not any more.
    @Test(arguments: [true, false])
    func c2_hidesNothingWithoutAReading(_ isShort: Bool) throws {
        mac.at(.milliseconds(2750)) { [mac] in
            #expect(mac.actions.contains(.position(500, CGPoint(x: 5052, y: 1959))))
            mac.cannotListDisplays = true
            if isShort { mac.after(.seconds(3)) { mac.cannotListDisplays = false } }
        }
        mac.onMove = { [mac] number in
            // The first window arrives late, so the displays fail before the second one is hidden.
            guard number == 500, !mac.cannotListDisplays, mac.now < .seconds(3) else { return }
            mac.windowsByNumber[500]?.frame.origin.x += 40
        }
        let report = try run()
        let hidings = zip(mac.actions, mac.actionTimes).filter { action, _ in
            if case .position(_, let point) = action { point.x >= 5052 } else { false }
        }.map(\.1)
        #expect(!hidings.contains { $0 > .milliseconds(2750) && $0 < .milliseconds(5750) })
        #expect(hidings.count == (isShort ? 4 : 1))
        #expect(report.lines[0].contains("did not list the displays") != isShort)
    }

    @Test func c8_noticesAMoveWithoutAResolution() throws {
        mac.at(.seconds(10)) { [mac] in
            mac.hideMode(4)
            mac.move(4, to: CGPoint(x: 3360, y: -500))
        }
        #expect(try run().text.contains("was connected, disconnected or changed"))
        #expect(mac.now < .seconds(40))
    }

    @Test(arguments: [true, false])
    func c8_saysIfADisplayCouldNotBeCompared(_ isListed: Bool) throws {
        mac.onRemove = { [mac] in if isListed { mac.hideMode(4) } else { mac.cannotListDisplays = true } }
        let report = try run()
        #expect(report.status == 1)
        #expect(report.lines[0].contains("comparison is incomplete") && report.lines[0].contains("LG Ultra HD"))
        #expect(!report.text.contains("All physical displays are the same"))
    }

    @Test func c8_doesNotStartWithoutAResolution() throws {
        mac.hideMode(4)
        _ = mac.readings()
        #expect(try run().lines[0].contains("did not give the resolution of LG Ultra HD"))
        #expect(mac.actions.isEmpty)
    }

    @Test func c8_comparesResolutionAndRefreshRate() throws {
        mac.onRemove = { [mac] in mac.change(2) { $0.state.refreshRate = 30 } }
        let report = try run(.own(putBack: true))
        #expect(report.status == 1)
        #expect(report.lines[0].contains("NOT the same"))
        #expect(report.lines[1].contains("TYPE-C") && report.lines[1].contains("30 Hz"))
        #expect(report.lines[2].contains("60 Hz"))
        #expect(mac.origins == [place])
    }

    @Test func c8_neverSetsAPhysicalPositionWithoutPutBack() throws {
        mac.onRemove = { [mac] in mac.move(4, to: .zero) }
        let report = try run()
        #expect(report.status == 1 && report.text.contains("run the test again with --put-back"))
        #expect(mac.origins == [place])
    }

    // MARK: 9

    @Test func c9_createsNothingIfADisplayMovedBefore() throws {
        mac.at(.milliseconds(200)) { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -500)) }
        let report = try run()
        #expect(mac.creations == 0 && report.status == 1)
        #expect(report.text.contains("was connected, disconnected or changed"))
    }

    @Test func c9_doesNotRetryAFailedDisplay() throws {
        mac.createdDisplay = nil
        let report = try run()
        #expect(report.status == 2 && mac.creations == 1)
        #expect(report.lines[0] == "macOS did not create the parking display.")
    }

    @Test func c9_stopsIfTheDisplayNeverAppears() throws {
        mac.onCreate = { [mac] in mac.displays.removeAll { $0.id == FakeParkingMac.parkingID } }
        #expect(try run().lines[0].contains("macOS did not list it"))
    }

    @Test func c9_stopsIfTheDisplayCannotBePlaced() throws {
        mac.placing = { _, _ in nil }
        #expect(try run().lines[0] == "macOS refused to place the parking display.")
        #expect(mac.movedWindows.isEmpty)
    }

    @Test func c9_refusesASecondTest() throws {
        mac.lockResult = .busy
        #expect(try run().lines[0].hasPrefix("Another parktest is running."))
        mac.lockResult = .failed
        #expect(try run().status == 2)
        #expect(mac.actions.isEmpty)
    }

    // MARK: 10

    /// `run` checks the order of the clean-up for every moment.
    @Test(arguments: Array(stride(from: 0, through: 22_000, by: 250)) + [2550, 2600, 2650, 2700])
    func c10_returnsTheWindowsWhenAskedToStop(_ milliseconds: Int) throws {
        addAppWindows()
        mac.at(.milliseconds(milliseconds)) { [mac] in mac.stopWasRequested = true }
        let report = try run()
        #expect(report.status == 2)
        #expect(report.lines[0] == "The test was stopped early.")
        #expect(mac.now < .milliseconds(milliseconds + 6000))
        #expect(!mac.displays.contains { $0.id == FakeParkingMac.parkingID })
    }

    /// The window is where it is when the state is read, not where an earlier look saw it.
    @Test func c12_seesAWindowThatIsTakenAwayDuringTheLastLook() throws {
        addAppWindows()
        mac.onRemove = { [mac] in
            mac.onAsk = { mac.windowsByNumber[3]?.frame.origin = CGPoint(x: 9000, y: 0) }
        }
        let report = try runApps("Safari")
        #expect(report.status == 1 && mac.saved != nil, "\(report.text)")
        #expect(!report.text.contains("yes, (3500, 200)"), "\(report.text)")
    }

    // MARK: 15

    private func addTerminal() {
        let warp = app(77, "Warp")
        mac.applications.append(warp)
        mac.add(4, warp, rect(100, 100, 900, 700))
    }

    @Test func c15_hidesEveryWindowButThoseOfTheTerminal() throws {
        addAppWindows()
        addTerminal()
        mac.add(5, notes, rect(200, 200, 300, 200), kind: .minimized)
        let report = try run(.apps(nil, putBack: false))
        #expect(report.status == 0, "\(report.text)")
        #expect(mac.movedWindows == [1, 2, 3])
        #expect(report.text.contains("Notes from U32J59x: yes") && report.text.contains("Notes from PA32QCV: yes"))
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600) && mac.frame(of: 2) == rect(300, 300, 700, 500))
        #expect(mac.frame(of: 3) == rect(3500, 200, 900, 700))
    }

    @Test func c15_refusesIfAnythingIsUncertain() throws {
        addAppWindows()
        addTerminal()
        mac.terminalPid = nil
        #expect(try run(.apps(nil, putBack: false)).lines[0].contains("could not be left out"))
        mac.terminalPid = 77
        mac.frozenUntil[safari.pid] = .seconds(100)
        #expect(try run(.apps(nil, putBack: false)).lines[0] == "Safari did not answer.")
        mac.frozenUntil = [:]
        mac.windowsByNumber = mac.windowsByNumber.filter { $0.key == 4 }
        #expect(try run(.apps(nil, putBack: false)).lines[0] == "No ordinary window is in view.")
        #expect(mac.actions.isEmpty)
    }

    /// As high as the highest display of the desk.
    @Test func c15_theDisplayIsHigherThanEveryOther() {
        #expect(deskDisplays.allSatisfy { $0.frame.height <= ParkingDisplay.size.height - 30 })
    }

    @Test func c3_correctsAChangedSizeAtOnce() throws {
        addAppWindows()
        mac.onMove = { [mac] number in
            guard mac.windowsByNumber[number]?.frame.minX ?? 0 >= parkingCorner.x else { return }
            mac.windowsByNumber[number]?.frame.size.height = 400
        }
        let report = try runApps("Safari")
        #expect(mac.frame(of: 3) == rect(3500, 200, 900, 700) && mac.saved == nil, "\(report.text)")
        #expect(report.status == 1 && report.text.contains("changed from 900 x 700 points to 900 x 400 points"), "\(report.text)")
        let back = try #require(mac.actions.firstIndex(of: .position(3, CGPoint(x: 3500, y: 200))))
        let sized = try #require(mac.actions.firstIndex(of: .size(3, CGSize(width: 900, height: 700))))
        #expect(mac.actionTimes[sized] - mac.actionTimes[back] < .milliseconds(50))
    }

    /// A window across two displays, as seen in the demo.
    private func moveOnRemoval() {
        mac.add(8, safari, rect(-1872, -483, 2160, 1410))
        mac.onRemove = { [mac] in mac.windowsByNumber[8]?.frame.origin.x = -2160 }
    }

    @Test func c3_returnsAWindowThatMacOSMovesWithTheDisplay() throws {
        moveOnRemoval()
        let report = try runApps("Safari")
        #expect(report.status == 0 && mac.saved == nil, "\(report.text)")
        #expect(mac.frame(of: 8) == rect(-1872, -483, 2160, 1410))
        #expect(mac.messages.contains { $0.contains("Returning them again: Safari") })
    }

    /// The owner takes hold of the window while it is returned again.
    @Test func c3_stopsReturningAWindowThatTheOwnerTakes() throws {
        moveOnRemoval()
        mac.onRemove = { [mac] in
            mac.windowsByNumber[8]?.frame.origin.x = -2160
            mac.onMove = { [mac] _ in
                mac.lastInput = mac.awake
                mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 50, y: 60)
            }
        }
        let report = try runApps("Safari")
        #expect(mac.frame(of: 8)?.origin == CGPoint(x: 50, y: 60))
        #expect(report.status == 1 && mac.saved != nil, "\(report.text)")
    }

    /// The test stops before this window is hidden, and macOS moves it all the same.
    @Test(arguments: [true, false])
    func c15_returnsAWindowThatWasNotHiddenYet(_ canReturn: Bool) throws {
        mac.add(1, notes, rect(300, 300, 700, 500))
        moveOnRemoval()
        mac.onMove = { [mac] _ in mac.stopWasRequested = true }
        mac.onRemove = { [mac] in
            mac.windowsByNumber[8]?.frame.origin.x = -2160
            if !canReturn { mac.ignoresMoves = [8] }
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.frame(of: 8)?.minX == (canReturn ? -1872 : -2160), "\(report.text)")
        #expect((mac.saved == nil) == canReturn, "\(report.text)")
    }

    /// As seen with a game: macOS moves a window when the display is added, and the test stops before it hides one.
    @Test(arguments: [true, false])
    func c15_dealsWithAWindowThatMovedWhenTheDisplayWasAdded(_ isInput: Bool) throws {
        mac.add(1, notes, rect(300, 300, 700, 500))
        mac.add(8, safari, rect(3377, 632, 1692, 1489))
        mac.onCreate = { [mac] in
            mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440)
            if isInput { mac.lastInput = mac.awake }
            mac.move(3, to: CGPoint(x: -4080, y: -1890))
        }
        mac.onRemove = { [mac] in mac.move(3, to: CGPoint(x: -2160, y: -1890)) }
        let report = try run(.apps(nil, putBack: isInput))
        #expect(report.text.contains("not tested"), "\(report.text)")
        if isInput {
            // The owner may have moved it, so it stays there and can be restored.
            #expect(mac.frame(of: 8)?.origin == CGPoint(x: 3360, y: 440))
            #expect(mac.saved != nil && report.text.contains("Not every window returned to its place: Safari"), "\(report.text)")
        } else {
            #expect(mac.frame(of: 8)?.origin == CGPoint(x: 3377, y: 632))
            #expect(mac.saved == nil, "\(report.text)")
        }
    }

    /// As seen with a game in front: macOS moved the window of Finder 3.5 seconds after the others.
    @Test(arguments: [false, true])
    func c15_returnsAWindowThatMacOSMovesLate(_ isInput: Bool) throws {
        mac.add(1, notes, rect(-2301, 624, 1680, 930))
        mac.onRemove = { [mac] in
            mac.after(.milliseconds(4500)) {
                mac.windowsByNumber[1]?.frame.origin = CGPoint(x: -2160, y: 624)
                if isInput { mac.lastInput = mac.awake }
            }
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.frame(of: 1)?.origin.x == (isInput ? -2160 : -2301), "\(report.text)")
        #expect((mac.saved != nil) == isInput, "\(report.text)")
        #expect(report.text.contains("Not every window returned to its place: Notes") == isInput, "\(report.text)")
    }

    /// Its application was still slow when the display was added, and the test stopped before its turn.
    @Test func c15_savesAWindowThatMovedLateAfterTheAdding() throws {
        stopAfterTheFirstOfTwo()
        mac.onMove = { [mac] _ in
            mac.stopWasRequested = true
            mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440)
        }
        mac.windowsByNumber[8]?.frame = rect(3377, 632, 1692, 1489)
        let report = try run(.apps(nil, putBack: false))
        #expect(report.status != 0 && mac.saved != nil, "\(report.text)")
        #expect(report.text.contains("Not every window returned to its place: Safari"), "\(report.text)")
    }

    @Test func c15_stopsWatchingAWindowThatNeverStays() throws {
        mac.add(1, notes, rect(-2301, 624, 1680, 930))
        mac.onRemove = { [mac] in
            mac.windowsByNumber[1]?.frame.origin = CGPoint(x: -2160, y: 624)
            mac.ignoresMoves = [1]
        }
        let start = mac.awake
        let report = try run(.apps(nil, putBack: false))
        #expect(report.status == 1 && mac.saved != nil, "\(report.text)")
        #expect(mac.awake - start < .seconds(90))
    }

    /// The test stops after the first window. The second one reaches past an edge and is moved by macOS.
    private func stopAfterTheFirstOfTwo() {
        mac.add(1, notes, rect(300, 300, 700, 500))
        mac.add(8, safari, rect(3365, 632, 1680, 1489))
        mac.onMove = { [mac] _ in mac.stopWasRequested = true }
    }

    @Test func c15_savesAWindowThatMovedAtTheRemovalDespiteInput() throws {
        stopAfterTheFirstOfTwo()
        mac.onRemove = { [mac] in
            mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440)
            mac.lastInput = mac.awake
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.frame(of: 8)?.origin == CGPoint(x: 3360, y: 440) && mac.saved != nil, "\(report.text)")
        #expect(report.text.contains("Not every window returned to its place: Safari"), "\(report.text)")
    }

    @Test func c15_leavesADisplacedWindowThatTheOwnerMovedLater() throws {
        stopAfterTheFirstOfTwo()
        mac.onCreate = { [mac] in mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440) }
        mac.onMove = { [mac] _ in
            mac.stopWasRequested = true
            mac.lastInput = mac.awake
            mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 100, y: 100)
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.frame(of: 8)?.origin == CGPoint(x: 100, y: 100) && mac.saved != nil, "\(report.text)")
    }

    @Test func c15_movesNoDisplacedWindowWhoseDisplayIsGone() throws {
        mac.add(8, safari, rect(3377, 632, 1692, 1489))
        mac.onCreate = { [mac] in
            mac.displays.removeAll { $0.id == 4 }
            mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 500, y: 100)
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.movedWindows.isEmpty && mac.frame(of: 8)?.origin == CGPoint(x: 500, y: 100), "\(report.text)")
    }

    /// While macOS changes to another Space, its windows seem to slide away.
    @Test func c15_isNotMisledByAChangeOfSpaces() throws {
        mac.add(1, notes, rect(-300, 300, 700, 500))
        mac.onCreate = { [mac] in mac.stopWasRequested = true }
        mac.onRemove = { [mac] in
            mac.windowsByNumber[1]?.frame.origin.x = -900
            mac.windowsByNumber[1]?.isReported = false
            mac.after(.seconds(2)) { mac.windowsByNumber[1]?.frame.origin.x = -300 }
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.movedWindows.isEmpty && mac.saved == nil, "\(report.text)")
    }

    /// The same for a window that was hidden and is back. It is returned once its Space is in view again.
    @Test(arguments: [true, false])
    func c15_asksForNoWindowOnAnotherSpace(_ comesBack: Bool) throws {
        moveOnRemoval()
        var isAway = false
        mac.onRemove = { [mac] in
            isAway = true
            mac.windowsByNumber[8]?.frame.origin.x = -2160
            mac.windowsByNumber[8]?.isReported = false
            mac.onMove = { _ in #expect(!isAway) }
            mac.after(.seconds(2)) {
                guard comesBack else { return }
                isAway = false
                mac.windowsByNumber[8]?.isReported = true
            }
        }
        let report = try runApps("Safari")
        #expect(mac.frame(of: 8)?.minX == (comesBack ? -1872 : -2160), "\(report.text)")
        #expect((mac.saved == nil) == comesBack && report.status == (comesBack ? 0 : 1), "\(report.text)")
    }

    /// The same, but its application does not answer meanwhile.
    @Test func c15_asksForNoWindowWhoseApplicationIsSilent() throws {
        moveOnRemoval()
        var requestsBefore = 0
        mac.onRemove = { [mac] in
            mac.windowsByNumber[8]?.frame.origin.x = -2160
            requestsBefore = mac.requestCount
            mac.frozenUntil = [safari.pid: mac.now + .seconds(2)]
            mac.after(.seconds(2)) { #expect(mac.requestCount == requestsBefore) }
        }
        let report = try runApps("Safari")
        #expect(mac.frame(of: 8)?.minX == -1872 && report.status == 0 && mac.saved == nil, "\(report.text)")
    }

    /// macOS moves the window at any moment, for example between two looks at it. It is returned or stays saved.
    @Test(arguments: 0..<30)
    func c15_neverForgetsAWindowThatMovesAtABadMoment(_ look: Int) throws {
        stopAfterTheFirstOfTwo()
        var looks = 0
        mac.onLook = { [mac] number in
            guard number == 8, mac.creations == 1 else { return }
            if looks == look { mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440) }
            looks += 1
        }
        let report = try run(.apps(nil, putBack: false))
        let isBack = mac.windowsByNumber[8]?.frame == rect(3365, 632, 1680, 1489)
        #expect(isBack == (mac.saved == nil), "\(report.text)")
        #expect(isBack || report.text.contains("Not every window returned to its place: Safari"), "\(report.text)")
    }

    @Test func c15_savesAWindowWhosePlaceWasUnknownBeforeTheRemoval() throws {
        stopAfterTheFirstOfTwo()
        mac.onMove = { [mac] _ in
            mac.stopWasRequested = true
            mac.withoutPlace = [8]
        }
        mac.onRemove = { [mac] in
            mac.withoutPlace = []
            mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440)
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.saved != nil && report.text.contains("Not every window returned to its place: Safari"), "\(report.text)")
    }

    /// The owner drags a window that is back, at any moment before the display is removed.
    /// The second place overlaps the parking display with one corner.
    @Test(arguments: 0..<4, [CGPoint(x: 3600, y: 300), CGPoint(x: 4900, y: 1700)])
    func c3_doesNotUndoADragBeforeTheRemoval(_ reading: Int, _ place: CGPoint) throws {
        addAppWindows()
        var (isReturning, readings) = (false, 0)
        var actionsBefore: Int?
        mac.at(.seconds(10)) { [mac] in
            mac.stopWasRequested = true
            isReturning = true
        }
        mac.onReadings = { [mac] in
            guard isReturning, mac.windowsByNumber[3]?.frame == rect(3500, 200, 900, 700), !mac.actions.contains(.remove)
            else { return }
            if readings == reading {
                mac.lastInput = mac.awake
                mac.windowsByNumber[3]?.frame.origin = place
                mac.now += .milliseconds(10)
                actionsBefore = mac.actions.count
            }
            readings += 1
        }
        // Without the usual check that no window is on the parking display, because the owner put it there.
        let test = ParkingTest(.apps(["Notes", "Safari"], putBack: false), on: mac, settings: Settings())
        let report = try #require(test).run()
        // Otherwise this case tests nothing.
        let before = try #require(actionsBefore)
        #expect(!mac.actions[before...].contains(.position(3, CGPoint(x: 3500, y: 200))), "\(report.text)")
        #expect(mac.frame(of: 3)?.origin == place && mac.saved != nil, "\(report.text)")
    }

    /// More than an owner can have. Each is wide, so that the places on the main display overlap.
    @Test(.timeLimit(.minutes(10))) func c15_hidesAndReturnsManyWindows() throws {
        for number in 1...200 {
            mac.add(number, number % 2 == 0 ? notes : safari, rect(Double(number * 5), Double(30 + number), 1400, 1700))
        }
        let before = (1...200).map { mac.frame(of: $0) }
        let report = try run(.apps(nil, putBack: false))
        #expect(report.status == 0 && mac.saved == nil, "\(report.text)")
        #expect((1...200).map { mac.frame(of: $0) } == before)
        #expect(mac.movedWindows.count == 200)
    }

    /// Every window is slow to refuse, and its application still answers other questions.
    @Test func c12_manyStuckWindowsDoNotKeepTheDisplayForMinutes() throws {
        for number in 1...20 { mac.add(number, safari, rect(200, Double(number * 30), 800, 600)) }
        var stopped: Duration?
        mac.at(.seconds(15)) { [mac] in
            mac.stuckWindows = Set(1...20)
            mac.stopWasRequested = true
            stopped = mac.now
        }
        var removed: Duration?
        mac.onRemove = { [mac] in removed = mac.now }
        let report = try run(.apps(nil, putBack: false))
        #expect(try #require(removed) - #require(stopped) < .seconds(40))
        #expect(report.status != 0 && mac.saved != nil)
    }

    /// The application is slow to say that it answers, and the owner takes the window meanwhile.
    @Test func c12_asksForNoWindowThatWasTakenMeanwhile() throws {
        for number in 1...3 { mac.add(number, safari, rect(-1872, Double(number * 100 - 600), 2160, 900)) }
        var isRemoved = false
        mac.onRemove = { [mac] in
            isRemoved = true
            for number in 1...3 { mac.windowsByNumber[number]?.frame.origin.x = -2160 }
            mac.stuckWindows = [1, 2, 3]
        }
        var actionsBefore: Int?
        mac.onAnswers = { [mac] in
            guard isRemoved, actionsBefore == nil else { return }
            mac.lastInput = mac.awake
            actionsBefore = mac.requestCount
        }
        _ = try run(.apps(nil, putBack: false))
        #expect(mac.requestCount == (try #require(actionsBefore)) && mac.saved != nil)
    }

    /// macOS moves the window that was not hidden when the last look has already begun.
    @Test func c15_savesAWindowThatMovesDuringTheLastLook() throws {
        stopAfterTheFirstOfTwo()
        var looks = 0
        var last: Int?
        func count(_ number: Int) { if number == 8 { looks += 1 } }
        mac.onLook = count
        _ = try run(.apps(nil, putBack: false))
        last = looks
        // Once more, on a new Mac.
        let again = FakeParkingMac()
        again.add(1, notes, rect(300, 300, 700, 500))
        again.add(8, safari, rect(3365, 632, 1680, 1489))
        again.onMove = { _ in again.stopWasRequested = true }
        looks = 0
        again.onLook = { number in
            count(number)
            if number == 8, looks == last { again.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440) }
        }
        let report = try #require(ParkingTest(.apps(nil, putBack: false), on: again, settings: Settings())).run()
        #expect(again.frame(of: 8)?.minX == 3360 && again.saved != nil, "\(report.text)")
    }

    /// While the last application is asked at the end, a window that was checked already moves.
    @Test func c15_savesAWindowThatMovesAfterItWasChecked() throws {
        func run(moveAt ask: Int?) throws -> (asks: Int, mac: FakeParkingMac, report: ParkingReport) {
            let mac = FakeParkingMac()
            mac.add(1, notes, rect(-2000, 0, 800, 600))
            mac.add(3, safari, rect(3500, 200, 900, 700))
            var asks = 0
            mac.onAsk = {
                asks += 1
                if asks == ask { mac.windowsByNumber[1]?.frame.origin = CGPoint(x: 100, y: 100) }
            }
            let test = ParkingTest(.apps(["Notes", "Safari"], putBack: false), on: mac, settings: Settings())
            let report = try #require(test).run()
            return (asks, mac, report)
        }
        let first = try run(moveAt: nil)
        #expect(first.report.status == 0)
        let second = try run(moveAt: first.asks)
        #expect(second.mac.frame(of: 1)?.minX == 100 && second.mac.saved != nil && second.report.status == 1)
    }

    /// The owner moves a window that was never hidden, right after it was checked.
    @Test func c15_forgetsAWindowThatWasNotHiddenAndThatTheOwnerMoved() throws {
        func run(moveAt ask: Int?) throws -> (asks: Int, mac: FakeParkingMac) {
            let mac = FakeParkingMac()
            mac.add(1, notes, rect(-2000, 0, 800, 600))
            mac.add(2, safari, rect(200, 200, 800, 600))
            mac.add(3, safari, rect(3500, 200, 900, 700))
            mac.onMove = { _ in mac.stopWasRequested = true }
            var asks = 0
            mac.onAsk = {
                asks += 1
                if asks == ask { mac.windowsByNumber[2]?.frame.origin = CGPoint(x: 300, y: 300) }
            }
            _ = try #require(ParkingTest(.apps(nil, putBack: true), on: mac, settings: Settings())).run()
            return (asks, mac)
        }
        let first = try run(moveAt: nil)
        #expect(!first.mac.movedWindows.contains(2) && first.mac.saved == nil)
        let second = try run(moveAt: first.asks)
        #expect(second.mac.frame(of: 2)?.minX == 300 && second.mac.saved == nil)
    }

    /// The size is wrong only while the window is on its way.
    @Test func c4_saysThatTheSizeChangedOnTheWay() throws {
        addAppWindows()
        var moves = 0
        mac.onMove = { [mac] number in
            moves += 1
            guard moves == 2 else { return }
            let home = mac.windowsByNumber[number]?.frame ?? .zero
            mac.windowsByNumber[number]?.frame = CGRect(x: home.minX - 500, y: home.minY, width: 500, height: 600)
            mac.after(.milliseconds(300)) { mac.windowsByNumber[number]?.frame = home }
        }
        let report = try runApps("Notes")
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600) && mac.saved == nil)
        #expect(report.status == 1 && report.text.contains("On the way back, its size was 500 x 600 points"), "\(report.text)")
    }

    @Test func c15_saysThatAWindowThatWasNotHiddenChangedItsSize() throws {
        stopAfterTheFirstOfTwo()
        mac.onRemove = { [mac] in mac.windowsByNumber[8]?.frame = rect(3360, 440, 1000, 1489) }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.frame(of: 8) == rect(3365, 632, 1680, 1489) && mac.saved == nil, "\(report.text)")
        #expect(report.text.contains("On the way back, its size was 1000 x 1489 points"), "\(report.text)")
    }

    /// The Mac sleeps while the first of many windows returns, and macOS then gives no place for the others. They
    /// are not asked about one by one before the displays are steady.
    @Test func c12_asksForNothingRightAfterSleep() throws {
        for number in 1...20 { mac.add(number, safari, rect(200, Double(number * 30), 800, 600)) }
        var wokeAt: Duration?
        mac.at(.seconds(15)) { [mac] in
            mac.stopWasRequested = true
            mac.onMove = { _ in
                mac.onMove = { _ in }
                mac.sleep(for: .seconds(30))
                wokeAt = mac.now
                mac.withoutPlace = Set(2...20)
                mac.frozenUntil = [safari.pid: mac.now + .seconds(300)]
                mac.after(.seconds(4)) { mac.withoutPlace = [] }
                mac.after(.seconds(5)) { mac.frozenUntil = [:] }
            }
        }
        var steadyAt: Duration?
        mac.onSay = { [mac] in if $0.contains("The Mac slept") { steadyAt = steadyAt ?? mac.now } }
        let report = try run(.apps(nil, putBack: false))
        #expect(try #require(steadyAt) - #require(wokeAt) < .seconds(15), "\(report.text)")
    }

    /// The window has no place at one moment, is at home at the next, and moves seconds later.
    @Test func c15_watchesAWindowWhosePlaceWasUnknown() throws {
        stopAfterTheFirstOfTwo()
        mac.onMove = { [mac] _ in
            mac.stopWasRequested = true
            mac.withoutPlace = [8]
        }
        mac.onRemove = { [mac] in
            mac.withoutPlace = []
            mac.after(.seconds(3)) { mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440) }
        }
        let report = try run(.apps(nil, putBack: false))
        mac.wait(.seconds(10))
        #expect(mac.frame(of: 8)?.minX == 3360 && mac.saved != nil, "\(report.text)")
    }

    /// The owner drags a window that is back, and then the Mac sleeps. A key wakes it.
    @Test func c15_doesNotUndoADragBeforeSleep() throws {
        mac.add(1, notes, rect(-2301, 624, 1680, 930))
        var actionsBefore: Int?
        mac.onRemove = { [mac] in
            mac.after(.seconds(2)) {
                mac.lastInput = mac.awake
                mac.windowsByNumber[1]?.frame.origin = CGPoint(x: -1900, y: 500)
                actionsBefore = mac.requestCount
            }
            mac.after(.seconds(3)) {
                mac.sleep(for: .seconds(30))
                mac.lastInput = mac.awake
            }
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.requestCount == (try #require(actionsBefore)) && mac.saved != nil, "\(report.text)")
        #expect(report.text.contains("It was back, and was then moved during a click or a key press"), "\(report.text)")
    }

    /// The display leaves while the window before it is on its way.
    @Test func c15_movesNoWindowToADisplayThatIsGone() throws {
        mac.add(1, notes, rect(-1872, -483, 2160, 1410))
        mac.add(8, safari, rect(3365, 632, 1680, 1489))
        mac.onMove = { [mac] number in
            mac.stopWasRequested = true
            if mac.actions.contains(.remove), number == 1 { mac.displays.removeAll { $0.id == 4 } }
        }
        mac.onRemove = { [mac] in
            mac.windowsByNumber[1]?.frame.origin.x = -2160
            mac.windowsByNumber[8]?.frame.origin = CGPoint(x: 3360, y: 440)
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.actions.filter { $0 == .remove }.count == 1 && !mac.displays.contains { $0.id == 4 })
        #expect(!mac.movedWindows.contains(8) && mac.saved != nil, "\(report.text)")
    }

    /// Its monitor is unplugged just before the window would be returned again.
    @Test func c15_movesNoWindowThatWasNotHiddenIfItsDisplayLeavesNow() throws {
        mac.add(1, notes, rect(300, 300, 700, 500))
        mac.add(8, safari, rect(-1872, -483, 2160, 1410))
        mac.onMove = { [mac] _ in mac.stopWasRequested = true }
        mac.onRemove = { [mac] in mac.windowsByNumber[8]?.frame.origin.x = -2160 }
        mac.onSay = { [mac] text in
            if text.contains("Returning them again") { mac.displays.removeAll { $0.id == 3 } }
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.messages.contains { $0.contains("Returning them again: Safari") })
        #expect(!mac.movedWindows.contains(8) && mac.saved != nil, "\(report.text)")
    }

    /// The Mac sleeps while macOS could still move the window, and it does so after waking.
    @Test(arguments: [100, 1000, 3000])
    func c15_watchesAgainAfterSleep(_ milliseconds: Int) throws {
        mac.add(1, notes, rect(-2301, 624, 1680, 930))
        mac.onRemove = { [mac] in
            mac.after(.milliseconds(milliseconds)) {
                mac.sleep(for: .seconds(30))
                // Five seconds pass until the displays count as steady.
                mac.after(.seconds(9)) { mac.windowsByNumber[1]?.frame.origin = CGPoint(x: -2160, y: 624) }
            }
        }
        let report = try run(.apps(nil, putBack: false))
        // If the test ended before that, the window moves now and nobody returns it.
        mac.wait(.seconds(20))
        #expect(mac.frame(of: 1)?.origin.x == -2301 && mac.saved == nil, "\(report.text)")
    }

    /// After a click, nothing is returned any more, but a window that moves then is not forgotten.
    @Test func c15_goesOnWatchingAfterAClick() throws {
        mac.add(1, notes, rect(-2301, 624, 1680, 930))
        mac.onRemove = { [mac] in
            mac.after(.seconds(2)) { mac.lastInput = mac.awake }
            mac.after(.milliseconds(4500)) { mac.windowsByNumber[1]?.frame.origin = CGPoint(x: -2160, y: 624) }
        }
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.frame(of: 1)?.origin.x == -2160 && mac.saved != nil, "\(report.text)")
        #expect(report.text.contains("Not every window returned to its place: Notes"), "\(report.text)")
    }

    /// 80 points of it are on each of two displays.
    @Test func c15_hidesASmallWindowAcrossTwoDisplays() throws {
        mac.add(1, notes, rect(3280, 200, 160, 600))
        let report = try run(.apps(nil, putBack: false))
        #expect(mac.movedWindows == [1] && mac.frame(of: 1) == rect(3280, 200, 160, 600), "\(report.text)")
        #expect(report.status == 0 && mac.saved == nil, "\(report.text)")
    }

    @Test func c15_namesAWindowThatIsAlmostOutOfView() throws {
        addAppWindows()
        mac.add(6, safari, rect(5000, 500, 800, 600))
        let report = try run(.apps(nil, putBack: false))
        #expect(report.status == 0 && mac.movedWindows == [1, 2, 3], "\(report.text)")
        #expect(mac.messages.contains { $0.hasPrefix("Not hidden, because no display shows a usable piece") && $0.hasSuffix(": Safari (1).") })
    }

    /// Its place would now be another one, but `parktest` never moved it.
    @Test func c15_leavesAWindowThatWasNotHiddenIfItsDisplayIsGone() throws {
        mac.add(1, notes, rect(300, 300, 700, 500))
        mac.add(8, safari, rect(-1872, -483, 2160, 1410))
        mac.onMove = { [mac] number in if number == 1 { mac.displays.removeAll { $0.id == 3 } } }
        _ = try run(.apps(nil, putBack: false))
        #expect(!mac.movedWindows.contains(8))
        #expect(mac.frame(of: 8) == rect(-1872, -483, 2160, 1410))
    }

    @Test func c15_saysWhichWindowsAreLeftOut() throws {
        addAppWindows()
        addTerminal()
        mac.add(5, notes, rect(200, 200, 300, 200), kind: .other)
        mac.add(6, safari, rect(200, 200, 300, 200))
        mac.windowsByNumber[6]?.isReported = false
        let report = try run(.apps(nil, putBack: false))
        #expect(report.status == 0 && mac.movedWindows == [1, 2, 3], "\(report.text)")
        #expect(mac.messages.contains { $0.hasSuffix("identified: Notes (1), Safari (1).") }, "\(mac.messages)")
    }

    @Test(arguments: [true, false])
    func c3_leavesAWindowThatTheOwnerMayHaveMoved(_ isInput: Bool) throws {
        moveOnRemoval()
        mac.onRemove = { [mac] in
            mac.windowsByNumber[8]?.frame.origin.x = -2160
            if isInput { mac.lastInput = mac.awake } else { mac.move(4, to: CGPoint(x: 3360, y: -500)) }
        }
        let report = try runApps("Safari")
        #expect(report.status == 1 && mac.saved != nil, "\(report.text)")
        #expect(mac.frame(of: 8)?.minX == -2160)
    }

    @Test func c10_stopsBetweenTwoWindows() throws {
        addAppWindows()
        mac.onMove = { [mac] _ in mac.stopWasRequested = true }
        let report = try runApps("Notes", "Safari")
        #expect(report.status == 2)
        #expect(mac.movedWindows == [1])
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
        #expect(report.text.contains("Safari from LG Ultra HD: not tested"))
    }

    @Test func c10_returnsTheWindowsWhenADisplayIsConnected() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.displays.append(display(7, "iPad", rect(0, 1890, 1000, 700))) }
        let report = try runApps("Notes")
        #expect(mac.now < .seconds(20))
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
        #expect(report.status == 1)
        #expect(report.text.contains("iPad: was not connected at the start"))
    }

    @Test func c10_windowGoesToTheMainDisplayWhenItsOwnIsGone() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.displays.removeAll { $0.id == 3 } }
        let report = try runApps("Notes")
        #expect(mac.frame(of: 1) == rect(0, 30, 800, 600))
        #expect(report.text.contains("U32J59x: not connected"))
        #expect(report.text.contains("its display changed, so it is now at (0, 30)"))
    }

    /// The first return must not wait for the displays.
    @Test func c10_windowReturnsAfterItsDisplayWasGoneBriefly() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in
            mac.displays.removeAll { $0.id == 3 }
            mac.after(.milliseconds(500)) { #expect(mac.frame(of: 1) == rect(0, 30, 800, 600)) }
            mac.after(.milliseconds(700)) { mac.displays.append(deskDisplays[2]) }
        }
        let report = try runApps("Notes")
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
        #expect(report.text.contains("Notes from U32J59x: yes, at (-2000, 0)"))
    }

    @Test(arguments: [100, 300, 500, 700, 900])
    func c10_windowsReturnWhenTwoDisplaysLeaveOneAfterTheOther(_ milliseconds: Int) throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in
            mac.displays.removeAll { $0.id == 3 }
            mac.after(.milliseconds(milliseconds)) {
                mac.displays.removeAll { $0.id == 4 }
                mac.windowsByNumber[3]?.frame.origin = CGPoint(x: 100, y: 100)
            }
        }
        let report = try runApps("Notes", "Safari")
        #expect(mac.frame(of: 1) == rect(0, 30, 800, 600) && mac.frame(of: 3) == rect(30, 60, 900, 700))
        #expect(!report.text.contains("Not every window returned"))
    }

    @Test func c10_windowsFollowWhenTheMainDisplayLeaves() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in
            mac.displays.removeAll { $0.id == 1 }
            mac.after(.milliseconds(300)) {
                mac.displays = mac.displays.map {
                    var shown = $0
                    shown.state.frame.origin.y += 1890
                    shown.isMain = shown.id == 2
                    return shown
                }
            }
        }
        _ = try runApps("Safari")
        #expect(mac.frame(of: 3) == rect(3500, 2090, 900, 700))
    }

    @Test func c10_windowFollowsItsDisplay() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.move(4, to: CGPoint(x: 3360, y: 0)) }
        _ = try runApps("Safari")
        #expect(mac.frame(of: 3) == rect(3500, 1279, 900, 700))
    }

    @Test func c10_stopsIfTheParkingDisplayDisappears() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.displays.removeAll { $0.id == FakeParkingMac.parkingID } }
        let report = try runApps("Notes")
        #expect(report.lines[0].hasPrefix("The parking display moved or disappeared"))
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
    }

    @Test func c10_returnsTheOthersWhenAnApplicationStopsAnswering() throws {
        addAppWindows()
        mac.at(.milliseconds(500)) { [mac] in mac.frozenUntil = [2: .seconds(6)] }
        let report = try runApps("Notes", "Safari")
        #expect(report.lines[0] == "Safari did not answer, so the test stopped.")
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
        // Its request to hide can still be waiting, so the request to return must follow it.
        #expect(mac.actions.contains(.position(3, CGPoint(x: 3500, y: 200))))
        #expect(report.status == 2)
    }

    // MARK: 11

    @Test func c11_refusesWhenThereIsNoWayBack() throws {
        addAppWindows()
        mac.applications.append(app(8, "OmniWM", id: "com.barut.OmniWM.dev", background: true))
        mac.applications.append(app(9, "OmniSpaceWM", id: "works.summitcode.omnispacewm", background: true))
        mac.gatherWindows = nil
        mac.missingDisplayParts = ["CGVirtualDisplay"]
        mac.canNumberWindows = false
        mac.isTrusted = false
        let report = try runApps("Notes")
        #expect(report.status == 2)
        let words = ["OmniSpaceWM is running", "OmniWM is running", "gather-windows was not found", "Missing: CGVirtualDisplay",
            "_AXUIElementGetWindow", "Warp needs permission to control other applications", "No window was moved"]
        #expect(report.lines.count == words.count)
        for (line, word) in zip(report.lines, words) { #expect(line.contains(word)) }
        #expect(mac.actions.isEmpty)
    }

    // MARK: 12 and 13

    @Test func c12_namesAWindowThatDidNotReturn() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.ignoresMoves = [3] }
        let report = try runApps("Notes", "Safari")
        #expect(report.status == 1)
        #expect(report.lines[0] == "Not every window returned to its place: Safari. Look for it, or run "
            + "/tools/gather-windows")
        #expect(report.text.contains("Safari from LG Ultra HD: no, it is at (5082, 1989)"))
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
    }

    @Test func c12_waitsForAnApplicationButNotForever() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.frozenUntil = [2: .seconds(1000)] }
        let report = try runApps("Notes", "Safari")
        #expect(report.lines[0].contains("Safari"))
        #expect(mac.now < .seconds(50))
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
    }

    /// Each request to a frozen application takes a while, so it is asked only once in each round.
    @Test func c12_aFrozenApplicationWithManyWindowsDoesNotHoldUpTheOthers() throws {
        for number in 1...6 { mac.add(number, safari, rect(200, Double(number * 100), 800, 600)) }
        mac.add(7, notes, rect(300, 300, 800, 600))
        mac.at(.seconds(10)) { [mac] in
            mac.frozenUntil = [safari.pid: .seconds(1000)]
            mac.stopWasRequested = true
        }
        var isBackAt: Duration?
        mac.onMove = { [mac] number in if number == 7, mac.now > .seconds(10) { isBackAt = isBackAt ?? mac.now } }
        let report = try run(.apps(nil, putBack: false))
        #expect(try #require(isBackAt) < .seconds(17), "\(report.text)")
        #expect(mac.frame(of: 7) == rect(300, 300, 800, 600))
        #expect(report.text.contains("Not every window returned to its place: Safari") && mac.saved != nil, "\(report.text)")
    }

    @Test func c12_stuckWindowsDoNotKeepTheOthersOfTheirApplication() throws {
        for number in 1...5 { mac.add(number, safari, rect(200, Double(number * 100), 800, 600)) }
        mac.at(.seconds(10)) { [mac] in
            mac.stuckWindows = [1, 2, 3]
            mac.stopWasRequested = true
        }
        let report = try run(.apps(nil, putBack: false))
        for number in 4...5 { #expect(mac.frame(of: number) == rect(200, Double(number * 100), 800, 600), "\(report.text)") }
        #expect(report.status != 0 && mac.saved != nil)
    }

    /// The application answers, but moves nothing for the first five seconds.
    @Test func c10_theDisplayStaysUntilASlowWindowIsBack() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in
            mac.stopWasRequested = true
            mac.ignoresMoves = [1]
            mac.after(.seconds(5)) { mac.ignoresMoves = [] }
        }
        mac.onRemove = { [mac] in #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600)) }
        #expect(try runApps("Notes", "Safari").status == 2)
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600))
    }

    /// The same, and macOS does not say where the window is meanwhile.
    @Test(arguments: [true, false])
    func c10_theDisplayStaysWhileThePlaceOfAWindowIsUnknown(_ hasNoList: Bool) throws {
        addAppWindows()
        mac.withoutPlaceNorOwner = hasNoList
        mac.at(.seconds(10)) { [mac] in
            mac.stopWasRequested = true
            mac.ignoresMoves = [1]
            mac.withoutPlace = [1]
            mac.after(.seconds(5)) { (mac.ignoresMoves, mac.withoutPlace) = ([], []) }
        }
        mac.onRemove = { [mac] in #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600)) }
        #expect(try runApps("Notes", "Safari").status == 2)
        #expect(mac.frame(of: 1) == rect(-2000, 0, 800, 600) && mac.saved == nil)
    }

    /// During the whole return, macOS says nothing about one of the test windows.
    @Test func c10_asksItsOwnWindowBackWithoutItsPlace() throws {
        mac.at(.seconds(10)) { [mac] in mac.withoutPlace = [500] }
        let report = try run()
        #expect(mac.windowsByNumber[500]?.frame == mac.windowsByNumber[501]?.frame.offsetBy(dx: 0, dy: 1890))
        #expect(report.status == 1 && report.text.contains("no, macOS did not say where it is"))
    }

    /// The window is back at its original coordinates, and then its display moves by a few points or so far that
    /// it shows only a part of the window.
    @Test(arguments: [79, 1400])
    func c8_saysThatTheDisplayOfAReturnedWindowMoved(_ distance: Int) throws {
        addAppWindows()
        mac.onRemove = { [mac] in mac.move(4, to: CGPoint(x: 3360, y: -1079 + distance)) }
        let report = try runApps("Safari")
        let isInView = distance == 79
        #expect(report.status == 1 && mac.frame(of: 3) == rect(3500, 200, 900, 700))
        #expect(report.text.contains(
            "Safari from LG Ultra HD: yes, at (3500, 200), 900 x 700 points, but its display changed") == isInView)
        #expect((mac.saved == nil) == isInView)
    }

    /// Half of the window was on a display that has left.
    @Test func c12_aWindowThatWasOnTwoDisplaysGoesWhollyIntoView() throws {
        mac.add(1, notes, rect(-200, 100, 500, 400))
        mac.at(.seconds(10)) { [mac] in mac.displays.removeAll { $0.id == 3 } }
        _ = try runApps("Notes")
        #expect(mac.frame(of: 1) == rect(0, 30, 500, 400))
    }

    @Test func c12_reportsAWindowThatWasClosed() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.windowsByNumber[1] = nil }
        let report = try runApps("Notes")
        #expect(report.status == 1)
        #expect(report.text.contains("then it was closed"))
    }

    @Test func c12_namesAWindowWhoseDisplayLeavesDuringTheRemoval() throws {
        addAppWindows()
        mac.onRemove = { [mac] in mac.displays.removeAll { $0.id == 4 } }
        let report = try runApps("Notes", "Safari")
        #expect(report.text.contains("Not every window returned to its place: Safari."))
        #expect(report.text.contains("Notes from U32J59x: yes"))
    }

    @Test func c12_namesAWindowWhoseDisplayIsBackTooLate() throws {
        addAppWindows()
        mac.at(.seconds(10)) { [mac] in mac.displays.removeAll { $0.id == 3 } }
        mac.onRemove = { [mac] in mac.displays.append(deskDisplays[2]) }
        let report = try runApps("Notes")
        #expect(report.text.contains("Not every window returned to its place: Notes."))
        #expect(report.text.contains("Notes from U32J59x: no, it is at (0, 30)"))
    }

    /// The last measurement is taken after the display is gone.
    @Test func c12_noticesAWindowThatMovesWhenTheDisplayGoes() throws {
        addAppWindows()
        mac.onRemove = { [mac] in
            mac.windowsByNumber[1]?.frame.origin.x += 40
            mac.ignoresMoves = [1]
        }
        let report = try runApps("Notes")
        #expect(report.status == 1 && mac.saved != nil)
        #expect(report.lines[0].contains("Notes"))
    }

    @Test func c12_aDifferenceOfOnePointIsAllowed() throws {
        addAppWindows()
        mac.onRemove = { [mac] in mac.windowsByNumber[1]?.frame.origin.x += 1 }
        #expect(try runApps("Notes").status == 0)
    }

    @Test func c13_saysIfTheDisplayStays() throws {
        mac.removes = false
        let report = try run()
        #expect(report.status == 1)
        #expect(report.text.contains("The parking display is still there."))
        #expect(report.text.contains("Run parktest plan now"))
        #expect(!report.text.contains("All physical displays are the same"))
        #expect(report.lines.contains("  TYPE-C: yes, while the parking display was there"))
    }

    @Test func c13_waitsForASlowRemoval() throws {
        mac.removes = false
        mac.onRemove = { [mac] in
            mac.after(.seconds(10)) { mac.displays.removeAll { $0.id == FakeParkingMac.parkingID } }
        }
        #expect(try run().status == 0)
    }

    // MARK: 14

    @Test func c14_namesADisplayWithTheSameNumbers() throws {
        mac.displays.append(display(
            6, "Other", rect(5052, 0, 100, 100), vendor: ParkingDisplay.vendor, product: ParkingDisplay.product))
        #expect(try run().lines[0].hasPrefix("Other, at (5052, 0)"))
        #expect(ParkingReport.plan(on: mac).status == 2)
        #expect(mac.actions.isEmpty)
    }

    @Test func c14_checksTheNumbersAndReportsTheName() throws {
        #expect(try run().text.contains("macOS listed it as OmniSpaceWM Parking, vendor 53431, product 28528, serial 20311."))
    }

    @Test func c14_stopsIfMacOSChangesTheNumbers() throws {
        mac.createdDisplay?.serial = 0
        #expect(try run().lines[0].contains("other numbers"))
        #expect(mac.movedWindows.isEmpty)
    }

    /// AppKit can be late, or say nothing at all.
    @Test(arguments: [true, false])
    func c14_doesNotTakeAMissingNameForAWrongOne(_ isLate: Bool) throws {
        mac.createdDisplay?.hasName = false
        mac.createdDisplay?.name = "Display 99"
        if isLate {
            mac.at(.seconds(10)) { [mac] in
                mac.change(FakeParkingMac.parkingID) { ($0.hasName, $0.name) = (true, ParkingDisplay.name) }
            }
        }
        let report = try run()
        #expect(report.status == 0 && !report.text.contains("Display 99"))
        #expect(report.text.contains(isLate ? "listed it as OmniSpaceWM Parking" : "gave this program no name for it"))
    }

    @Test func c14_reportsAnotherName() throws {
        mac.createdDisplay?.name = "Display 99"
        let report = try run()
        #expect(report.status == 1 && report.text.contains("listed it as Display 99, not as OmniSpaceWM Parking"))
    }
}

@Suite struct ParkingPlaceTests {
    private func corner(_ frames: CGRect...) -> CGPoint? {
        let displays = frames.enumerated().map { display(UInt32($0.offset), "\($0.offset)", $0.element) }
        guard let place = ParkingPlace(beside: displays) else { return nil }
        // A window as large as all displays together must not reach any of them.
        let window = CGRect(origin: place.frame.origin, size: CGSize(width: 20_000, height: 20_000))
        #expect(!frames.contains { $0.covers(window) })
        #expect(ParkingPlace.touchesOneCornerOnly(place.frame, frames))
        return place.frame.origin
    }

    @Test func c2_oneDisplay() {
        #expect(corner(rect(0, 0, 1728, 1117)) == CGPoint(x: 1728, y: 1117))
    }

    @Test func c2_theDesk() {
        #expect(ParkingPlace(beside: deskDisplays)?.frame.origin == parkingCorner)
    }

    @Test func c2_theTravelDisplays() {
        let builtIn = rect(0, 0, 1728, 1117)
        let iPad = rect(200, 1117, 1024, 768)
        #expect(corner(builtIn, iPad) == CGPoint(x: 1224, y: 1885)
            || corner(builtIn, iPad) == CGPoint(x: 1728, y: 1117))
        #expect(corner(builtIn, iPad, rect(1728, 0, 1080, 1920)) == CGPoint(x: 2808, y: 1920))
        #expect(corner(builtIn, iPad, rect(-1080, 0, 1080, 1920)) != nil)
    }

    @Test func c2_mirroredDisplaysShareACorner() {
        #expect(corner(rect(0, 0, 1000, 800), rect(0, 0, 1000, 800)) == CGPoint(x: 1000, y: 800))
    }

    @Test func c2_anyArrangementHasAPlace() {
        for x in stride(from: -1500.0, through: 1500, by: 100) {
            for y in stride(from: -1200.0, through: 1200, by: 100) {
                let second = rect(x, y, 900, 1100)
                guard !rect(0, 0, 1500, 1000).covers(second) else { continue }
                #expect(corner(rect(0, 0, 1500, 1000), second) != nil)
            }
        }
    }

    @Test func c2_edgesAndSecondCornersAreRefused() {
        let one = rect(0, 0, 100, 100)
        #expect(!ParkingPlace.touchesOneCornerOnly(rect(100, 0, 50, 50), [one]))
        #expect(!ParkingPlace.touchesOneCornerOnly(rect(90, 90, 50, 50), [one]))
        #expect(!ParkingPlace.touchesOneCornerOnly(rect(101, 101, 50, 50), [one]))
        #expect(!ParkingPlace.touchesOneCornerOnly(rect(100, 100, 50, 50), [one, rect(150, 150, 50, 50)]))
    }
}

@Suite struct ParkingCommandTests {
    @Test func readsTheCommands() throws {
        #expect(try ParkingCommand(["plan"]) == .plan)
        #expect(try ParkingCommand(["own", "--put-back"]) == .own(putBack: true))
        #expect(try ParkingCommand(["apps", "--apps", "Notes, Google Chrome"])
            == .apps(["Notes", "Google Chrome"], putBack: false))
        #expect(try ParkingCommand(["apps", "--all"]) == .apps(nil, putBack: false))
        #expect(try ParkingCommand(["apps", "--put-back", "--all", "--hold", "2"]) == .apps(nil, putBack: true, hold: 2))
        #expect(try ParkingCommand(["fights-back"]) == .fightsBack(putBack: false))
        #expect(try ParkingCommand(["fights-back", "--put-back"]) == .fightsBack(putBack: true))
        #expect(try ParkingCommand(["restore"]) == .restore)
        #expect(try ParkingCommand(["log"]) == .log)
        #expect(try ParkingCommand(["own", "--hold", "1"]) == .own(putBack: false, hold: 1))
        #expect(try ParkingCommand(["apps", "--hold", "60", "--apps", "Notes", "--put-back"])
            == .apps(["Notes"], putBack: true, hold: 60))
        #expect(try ParkingCommand(["reopens", "--put-back"]) == .reopens(putBack: true))
        #expect(try ParkingCommand(["apps", "--put-back", "--apps", "Notes"]) == .apps(["Notes"], putBack: true))
    }

    @Test(arguments: [
        [], ["plan", "--put-back"], ["own", "--apps", "Notes"], ["apps"], ["restore", "--put-back"], ["restore", "--hold", "10"],
        ["plan", "--hold", "10"], ["own", "--hold"], ["own", "--hold", "0"], ["own", "--hold", "61"], ["own", "--hold", "1.5"],
        ["own", "--hold", "ten"], ["own", "--hold", "-1"], ["own", "--hold", "5", "--hold", "5"], ["fights-back", "--hold", "10"],
        ["apps", "--apps"], ["apps", "--apps", ""], ["apps", "--apps", "Notes,,Finder"], ["apps", "Notes"],
        ["apps", "--apps", "Notes", "--apps", "Finder"], ["apps", "--apps", "Notes", "--all"], ["apps", "--all", "--all"],
        ["apps", "--all", "--apps", "Notes"], ["log", "--put-back"], ["log", "2"], ["own", "--all"], ["fights-back", "--apps", "Notes"], ["reopens", "--hold", "10"],
    ])
    func refusesABadOption(_ arguments: [String]) {
        #expect(throws: ParkingCommand.Bad.self) { try ParkingCommand(arguments) }
    }
}
