import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Testing

@testable import OmniSpaceParkCore

/// Windows that move away by themselves after each return, as the window did in which Finder shows its progress.
@MainActor
@Suite struct SelfMoveTests {
    /// Across the U32J59x and the TYPE-C, and where the window goes instead: wholly on the U32J59x.
    private let home = rect(-311, -541, 404, 149)
    private let away = CGPoint(x: -404, y: -541)
    /// Partly past the left edge of the U32J59x.
    private let outside = CGPoint(x: -2300, y: -541)
    /// Wholly on the LG Ultra HD, so macOS has no reason to move it.
    private let inside = rect(3500, 200, 900, 700)
    /// Across the PA32QCV and the LG Ultra HD.
    private let across = rect(3000, 300, 800, 600)

    private func line(_ times: Int = 5) -> String {
        "Notes moved its window 1 back by itself \(times) times, so it was left there. It is in view at (-404, -541), 404 x 149 points."
    }

    /// Moves window 1 away shortly after each return, so many times.
    private func makeRestless(_ mac: FakeParkingMac, from home: CGRect, to place: CGPoint, times: Int = .max, after pause: Duration = .milliseconds(200)) {
        var left = times
        mac.onMove = { [mac] number in
            guard number == 1, left > 0, mac.windowsByNumber[1]?.frame.origin == home.origin else { return }
            left -= 1
            mac.after(pause) { mac.windowsByNumber[1]?.frame.origin = place }
        }
    }

    private func requests(_ window: Int, to place: CGPoint, _ mac: FakeParkingMac) -> Int {
        mac.actions.count { $0 == .position(window, place) }
    }

    private struct Outcome {
        let mac: FakeParkingMac
        let report: ParkingReport
        let log: MemoryLog
        @MainActor var left: [Int]? { mac.saved.flatMap(SavedWindows.init)?.windows.map(\.number) }
        func lines(with text: String) -> [String] { report.lines.filter { $0.contains(text) } }
    }

    /// With `isRestore`, a first `parktest` is killed, and `parktest restore` meets the restless window.
    private func run(
        _ isRestore: Bool, _ json: String = "{}", from home: CGRect? = nil, others: Bool = false,
        _ prepare: (FakeParkingMac) -> Void
    ) throws -> Outcome {
        var mac = FakeParkingMac()
        mac.add(1, notes, home ?? self.home)
        if others {
            mac.add(2, safari, across)
            mac.add(3, safari, inside)
        }
        if isRestore {
            var crashed: FakeParkingMac?
            mac.at(.seconds(10)) { [mac] in crashed = mac.afterCrash() }
            _ = try #require(ParkingTest(.apps(nil, putBack: false), on: mac, settings: Settings())).run()
            mac = try #require(crashed)
        }
        prepare(mac)
        let settings = try Settings(json: Data(json.utf8))
        let command = isRestore ? ParkingCommand.restore : .apps(nil, putBack: false)
        let log = MemoryLog()
        let runLog = RunLog(try #require(command.logTitle), of: settings, pid: mac.pid, to: log, start: Date())
        let logged = LoggedParkingMac(mac, log: runLog)
        let report: ParkingReport
        if isRestore {
            let file = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID()).json")
            try Data(json.utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            report = ParkingRestore(on: logged, settings: SettingsFile(path: file.path)).run()
        } else {
            report = try #require(ParkingTest(command, on: logged, settings: settings)).run()
        }
        #expect(runLog.finish(report.text, status: report.status) == nil)
        return Outcome(mac: mac, report: report, log: log)
    }

    private let blame = ["Not every window returned", "Not returned", "Still saved", "quit the application"]

    @Test(arguments: [false, true], [5, 2])
    func isLeftWhereItIsInView(_ isRestore: Bool, _ most: Int) throws {
        let outcome = try run(isRestore, "{ \"parking.selfMoves\": \(most) }") { makeRestless($0, from: home, to: away) }
        let text = outcome.report.text
        #expect(outcome.lines(with: "back by itself") == [line(most)], "\(text)")
        #expect(requests(1, to: home.origin, outcome.mac) == most, "\(text)")
        #expect(outcome.mac.saved == nil && outcome.report.status == (isRestore ? 0 : 1), "\(text)")
        for words in blame { #expect(!text.contains(words), "\(text)") }
        let detail = isRestore
            ? "  Notes: found at (5052, 1959), 404 x 149 points, on no display. It moved away by itself \(most) times after it "
                + "was back, and is at (-404, -541), 404 x 149 points"
            : "  Notes from U32J59x: no, it is at (-404, -541), 404 x 149 points. It moved away by itself \(most) times after it "
                + "was back. At the start: at (-311, -541), 404 x 149 points, scale 1x"
        #expect(outcome.lines(with: "It moved away by itself") == [detail], "\(text)")
        let logged = outcome.log.lines.filter { $0.contains("Notes, window 1: ") && ($0.contains("by itself") || $0.contains("at the end")) }
        #expect(logged.map { String($0.dropFirst(14)) } == [
            "Notes, window 1: it moved away by itself \(most) times after it was back, so it is not asked to return any more",
            "Notes, window 1: at the end, left in view where it moved itself",
        ])
        #expect(outcome.log.lines.contains { $0.contains("No known case was seen") })
    }

    @Test(arguments: [false, true])
    func staysSavedIfItIsNotWhollyInView(_ isRestore: Bool) throws {
        let outcome = try run(isRestore) { makeRestless($0, from: home, to: outside) }
        let text = outcome.report.text
        #expect(requests(1, to: home.origin, outcome.mac) == 5, "\(text)")
        #expect(outcome.left == [1] && outcome.report.status == 1, "\(text)")
        #expect(outcome.lines(with: "back by itself") == [], "\(text)")
        #expect(text.contains(isRestore ? "Still saved: Notes." : "Not every window returned to its place: Notes."), "\(text)")
        if isRestore { #expect(text.contains("That can interrupt its work, such as copying in Finder."), "\(text)") }
    }

    @Test(arguments: [false, true])
    func returnsIfItStaysAfterFour(_ isRestore: Bool) throws {
        let outcome = try run(isRestore) { makeRestless($0, from: home, to: away, times: 4) }
        #expect(outcome.mac.frame(of: 1) == home && outcome.mac.saved == nil, "\(outcome.report.text)")
        #expect(outcome.report.status == 0 && outcome.lines(with: "by itself") == [], "\(outcome.report.text)")
    }

    /// macOS moves the window across two displays once, late.
    @Test(arguments: [false, true])
    func holdsUpNoOtherWindow(_ isRestore: Bool) throws {
        let outcome = try run(isRestore, others: true) { mac in
            makeRestless(mac, from: home, to: away)
            let move = { [mac] in _ = mac.windowsByNumber[2]?.frame.origin = CGPoint(x: 3360, y: 300) }
            // `restore` waits for five steady seconds, and needs about three to give up window 1.
            if isRestore { mac.at(.milliseconds(5500)) { move() } } else { mac.onRemove = { [mac] in mac.after(.seconds(1), move) } }
        }
        let text = outcome.report.text
        #expect(outcome.mac.frame(of: 2) == across && outcome.mac.frame(of: 3) == inside, "\(text)")
        #expect(requests(2, to: across.origin, outcome.mac) == 2 && requests(3, to: inside.origin, outcome.mac) == 1, "\(outcome.log.text)")
        #expect(outcome.lines(with: "back by itself") == [line()], "\(text)")
        #expect(outcome.mac.saved == nil && outcome.report.status == (isRestore ? 0 : 1), "\(text)")
    }

    /// Only the other window is still saved, and only its application is named.
    @Test(arguments: [false, true])
    func anotherWindowStaysSaved(_ isRestore: Bool) throws {
        let outcome = try run(isRestore, others: true) { mac in
            makeRestless(mac, from: home, to: away)
            mac.stuckWindows = [3]
            if !isRestore {
                mac.stuckWindows = []
                mac.at(.seconds(10)) { [mac] in mac.stuckWindows = [3] }
            }
        }
        #expect(outcome.left == [3] && outcome.report.status == 1, "\(outcome.report.text)")
        // Each request that gets no answer takes five seconds, so there is none in the extra rounds of `restore`.
        if isRestore { #expect(requests(3, to: inside.origin, outcome.mac) == 2) }
        let names = isRestore ? "Not returned: Safari." : "Not every window returned to its place: Safari."
        #expect(outcome.report.text.contains(names), "\(outcome.report.text)")
        #expect(outcome.lines(with: "back by itself") == [line()])
    }

    /// One wholly on a display, which `restore` does not watch for late moves.
    @Test(arguments: [false, true])
    func doesNotDependOnAnEdge(_ isRestore: Bool) throws {
        let outcome = try run(isRestore, from: inside) { makeRestless($0, from: inside, to: CGPoint(x: 3600, y: 900)) }
        #expect(requests(1, to: inside.origin, outcome.mac) == 5, "\(outcome.report.text)")
        #expect(outcome.lines(with: "back by itself").count == 1 && outcome.mac.saved == nil, "\(outcome.report.text)")
    }

    /// Never arrives, or changes its size in its place after each return.
    @Test(arguments: [false, true], [false, true])
    func anyOtherWindowThatIsNotBackStaysSaved(_ isRestore: Bool, _ changesSize: Bool) throws {
        let outcome = try run(isRestore) { mac in
            mac.onMove = { [mac] _ in
                guard mac.windowsByNumber[1]?.frame.origin == home.origin else { return }
                if changesSize {
                    mac.after(.milliseconds(200)) { mac.windowsByNumber[1]?.frame.size.width = 300 }
                } else {
                    mac.windowsByNumber[1]?.frame.origin = away
                }
            }
        }
        #expect(outcome.lines(with: "by itself") == [], "\(outcome.report.text)")
        if changesSize {
            // At the end, it can have its size for a moment.
            #expect(isRestore || requests(1, to: home.origin, outcome.mac) > 10)
        } else {
            #expect(outcome.left == [1] && outcome.report.status == 1, "\(outcome.report.text)")
        }
    }

    /// When the displays change, macOS can move a window. That one is not counted, and the later one is the first.
    @Test func doesNotCountAMoveWithTheDisplays() throws {
        let outcome = try run(false, #"{ "parking.selfMoves": 2 }"#) { mac in
            mac.lookTakes = .milliseconds(1)
            mac.onRemove = { [mac] in
                mac.windowsByNumber[1]?.frame.origin = away
                mac.after(.seconds(3)) { mac.windowsByNumber[1]?.frame.origin = away }
            }
        }
        #expect(outcome.mac.frame(of: 1) == home && outcome.report.status == 0, "\(outcome.report.text)")
    }

    /// A display moves for a moment after the first time that the window left. Then two more times are not too many yet.
    @Test(arguments: [false, true])
    func aChangeOfTheDisplaysStartsTheCountAgain(_ isRestore: Bool) throws {
        let outcome = try run(isRestore, #"{ "parking.selfMoves": 3 }"#) { mac in
            makeRestless(mac, from: home, to: away, times: 4)
            let restless = mac.onMove
            var returns = 0
            mac.onMove = { [mac] number in
                restless(number)
                guard mac.windowsByNumber[1]?.frame.origin == home.origin else { return }
                returns += 1
                guard returns == 2 else { return }
                mac.after(.milliseconds(100)) { mac.move(4, to: CGPoint(x: 3400, y: -1079)) }
                mac.after(.milliseconds(150)) { mac.move(4, to: CGPoint(x: 3360, y: -1079)) }
            }
        }
        #expect(outcome.mac.frame(of: 1) == home && outcome.mac.saved == nil, "\(outcome.log.text)")
        #expect(outcome.lines(with: "away by itself") == [], "\(outcome.report.text)")
    }

    /// It was given up before the change was seen, and is asked again on the displays as they are then.
    /// Then a move during a click is known case 2 again.
    @Test(arguments: [false, true]) func aChangeOfTheDisplaysEndsGivingUpInRestore(_ isClicked: Bool) throws {
        let outcome = try run(true, #"{ "parking.selfMoves": 2 }"#) { mac in
            makeRestless(mac, from: home, to: away, times: 2)
            if isClicked {
                mac.at(.milliseconds(11_200)) { [mac] in
                    mac.lastInput = mac.awake
                    mac.windowsByNumber[1]?.frame.origin = away
                }
            }
            var isChanged = false
            mac.onLook = { [mac] _ in
                // At the end of the watch, which begins 5.8 seconds after the start and ends at 6.
                guard !isChanged, mac.now >= .seconds(6), mac.windowsByNumber[1]?.frame.origin == away else { return }
                isChanged = true
                mac.move(4, to: CGPoint(x: 3400, y: -1079))
                mac.move(4, to: CGPoint(x: 3360, y: -1079))
            }
        }
        #expect(outcome.log.text.contains("is not asked to return any more"), "\(outcome.log.text)")
        #expect((outcome.mac.frame(of: 1) == home) != isClicked && (outcome.mac.saved == nil) != isClicked, "\(outcome.log.text)")
        #expect(outcome.log.text.contains("KNOWN CASE 2") == isClicked, "\(outcome.log.text)")
    }

    /// The further passes of `restore` are only for the restless window.
    @Test func looksOnlyAtTheRestlessWindowAgain() throws {
        func looks(_ times: Int) throws -> Int {
            var looks = 0
            _ = try run(true, #"{ "parking.selfMoves": 20 }"#, from: rect(3500, 1000, 400, 300), others: true) { mac in
                makeRestless(mac, from: rect(3500, 1000, 400, 300), to: CGPoint(x: 3600, y: 1100), times: times)
                mac.onLook = { if $0 == 3 { looks += 1 } }
            }
            return looks
        }
        #expect(try looks(1) == looks(15))
    }

    /// The owner clicks during the watch, so nothing is moved any more.
    @Test func noFurtherPassAfterAClick() throws {
        let place = CGPoint(x: 3600, y: 900)
        let outcome = try run(true, #"{ "parking.windowsMoveLate": 20 }"#, from: inside, others: true) { mac in
            makeRestless(mac, from: inside, to: place, times: 1)
            mac.at(.seconds(7)) { [mac] in mac.lastInput = mac.awake }
            // It was still back after the click, so the owner did not move it.
            mac.at(.seconds(8)) { [mac] in mac.windowsByNumber[1]?.frame.origin = place }
        }
        #expect(requests(1, to: inside.origin, outcome.mac) == 2 && outcome.left == [1], "\(outcome.log.text)")
    }

    /// The first run finds the last question to the application, and the second has the event right then.
    @Test(arguments: [false, true], ["moves", "display", "sleep"])
    func keepsThePlaceIfSomethingChangesAtTheEnd(_ isRestore: Bool, _ event: String) throws {
        var count = 0
        _ = try run(isRestore, others: true) { mac in
            makeRestless(mac, from: home, to: away)
            mac.onAsk = { count += 1 }
        }
        var asks = 0
        let outcome = try run(isRestore, others: true) { mac in
            makeRestless(mac, from: home, to: away)
            mac.onAsk = { [mac] in
                asks += 1
                guard asks == count else { return }
                switch event {
                case "moves": mac.windowsByNumber[1]?.frame.origin = outside
                case "display": mac.move(2, to: CGPoint(x: 100, y: -1890))
                default: mac.sleep(for: .seconds(30))
                }
            }
        }
        #expect(asks == count)
        // Its place is still saved, so it was not left there.
        #expect(outcome.lines(with: "so it was left there") == [], "\(outcome.report.text)")
        #expect(outcome.left == (event == "moves" ? [1] : [1, 2, 3]) && outcome.report.status == 1, "\(outcome.report.text)")
    }

    /// It is wholly on a display, but the menu bar covers all of it.
    @Test func cannotStayBehindTheMenuBar() {
        let mac = FakeParkingMac()
        #expect(!mac.canStay(rect(100, 0, 400, 25), on: deskDisplays))
        #expect(mac.canStay(rect(100, 0, 400, 300), on: deskDisplays))
        #expect(mac.canStay(home, on: deskDisplays) && !mac.canStay(CGRect(origin: outside, size: home.size), on: deskDisplays))
    }

    /// It leaves so late that it seems to be back, and is given up only during the watch for late moves.
    @Test(arguments: [false, true])
    func isLeftDuringTheWatch(_ isRestore: Bool) throws {
        let outcome = try run(isRestore, #"{ "parking.windowsMoveLate": 20 }"#) {
            makeRestless($0, from: home, to: away, after: .seconds(1))
        }
        #expect(requests(1, to: home.origin, outcome.mac) == 5, "\(outcome.report.text)")
        #expect(outcome.lines(with: "back by itself") == [line()] && outcome.mac.saved == nil, "\(outcome.report.text)")
        #expect(outcome.mac.messages.count { $0.contains("Returning them again: Notes.") } == (isRestore ? 0 : 4))
    }

    /// Given up during the watch, it comes back and leaves once more, now during a click. That is not why it was left.
    @Test func isNotKnownCase2() throws {
        let outcome = try run(false, #"{ "parking.windowsMoveLate": 20 }"#) { mac in
            makeRestless(mac, from: home, to: outside, after: .seconds(1))
            mac.onRemove = { [mac] in
                mac.after(.seconds(14)) { mac.windowsByNumber[1]?.frame = home }
                mac.after(.seconds(16)) {
                    mac.lastInput = mac.awake
                    mac.windowsByNumber[1]?.frame.origin = outside
                }
            }
        }
        let text = outcome.log.text
        let givenUp = try #require(text.range(of: "it is not asked to return any more"), "\(text)")
        #expect(text[givenUp.upperBound...].contains("Notes, window 1: it is at (-311, -541)"), "\(text)")
        #expect(outcome.left == [1] && !text.contains("KNOWN CASE"), "\(text)")
    }
}
