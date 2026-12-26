import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Synchronization
import Testing

@testable import OmniSpaceParkCore

/// Keeps the text of a log.
final class MemoryLog: LogWriter {
    private let all = Mutex("")
    private let problem: String?
    /// The last line at each moment when the run waited for the log.
    private let waits = Mutex<[String]>([])

    init(problem: String? = nil) { self.problem = problem }

    var text: String { all.withLock { $0 } }
    var lines: [String] { text.split(separator: "\n").map(String.init) }
    func write(_ text: String) { all.withLock { $0 += text } }
    func catchUp() { waits.withLock { $0.append(lines.last ?? "") } }
    /// Whether the run waited only after each of so many requests was answered.
    func waitedOnlyAfterAnswers(_ count: Int) -> Bool {
        waits.withLock { waits in
            waits.count == count && waits.allSatisfy { $0.contains(": the request took") || $0.contains(": NO ANSWER after") }
        }
    }
    func close() -> String? { problem }
}

/// The criteria are those of story S1.10. Every window is invented, and every log stays in memory.
@MainActor
@Suite struct RunLogTests {
    /// What happens in a run, on a new fake Mac.
    struct Scenario: CustomTestStringConvertible, Sendable {
        let name: String
        var command = ParkingCommand.apps(nil, putBack: false)
        /// Kills the run at this moment, and runs `parktest restore` after `prepare`.
        var killedAt: Duration?
        let prepare: @MainActor @Sendable (FakeParkingMac) -> Void
        var testDescription: String { name }
    }

    struct Outcome {
        let mac: FakeParkingMac
        let report: ParkingReport
        let log: MemoryLog
        var cases: [String] { log.lines.filter { $0.contains("KNOWN CASE") } }
    }

    private func run(_ scenario: Scenario, isLogged: Bool = true) throws -> Outcome {
        var mac = FakeParkingMac()
        let log = MemoryLog()
        if let time = scenario.killedAt {
            mac.add(1, notes, edge)
            mac.add(3, safari, inside)
            var crashed: FakeParkingMac?
            mac.at(time) { [mac] in crashed = mac.afterCrash() }
            _ = try #require(ParkingTest(scenario.command, on: mac, settings: Settings())).run()
            mac = try #require(crashed)
        }
        scenario.prepare(mac)
        let command = scenario.killedAt == nil ? scenario.command : .restore
        let runLog = RunLog(try #require(command.logTitle), of: Settings(), pid: mac.pid, to: log, start: Date())
        let logged: any ParkingMac = isLogged ? LoggedParkingMac(mac, log: runLog) : mac
        let report = command == .restore
            ? ParkingRestore(on: logged, settings: SettingsFile(path: "/no/such/file")).run()
            : try #require(ParkingTest(command, on: logged, settings: Settings())).run()
        #expect(runLog.finish(report.text, status: report.status) == nil)
        return Outcome(mac: mac, report: report, log: log)
    }

    /// Reaches past an edge of the U32J59x, so `parktest` watches it after the parking display is gone.
    private nonisolated static let edge = rect(-2301, 624, 1680, 930)
    private nonisolated static let inside = rect(3500, 200, 900, 700)
    private nonisolated static let dragged = CGPoint(x: -1900, y: 500)
    private var edge: CGRect { Self.edge }
    private var inside: CGRect { Self.inside }

    // MARK: 1

    @Test func c1_hasEveryRequestAndTheResult() throws {
        let scenario = Scenario(name: "", command: .apps(["Notes"], putBack: false)) { mac in
            mac.add(1, notes, Self.inside)
            mac.lookTakes = .milliseconds(1)
            mac.onMove = { [mac] _ in mac.now += .milliseconds(12) }
        }
        let outcome = try run(scenario)
        let text = outcome.log.text
        #expect(text.hasPrefix("omnipark log 5e0c8a41: parktest apps --apps, process 50, started "))
        #expect(text.contains("Result, with exit status 0:\n\(outcome.report.text)\n"))
        for message in outcome.mac.messages { #expect(text.contains("Printed: \(message)")) }
        #expect(outcome.log.lines.count { $0.contains(": asked to ") } == outcome.mac.requestCount)
        let asked = outcome.log.lines.filter { $0.contains("Notes, window 1: ") }.map { String($0.dropFirst(14)) }
        #expect(asked == [
            "Notes, window 1: asked to move to (5052, 1959). It was last seen at (3500, 200), 900 x 700 points",
            "Notes, window 1: the request took 0.012 seconds",
            "Notes, window 1: it is at (5052, 1959), 900 x 700 points",
            "Notes, window 1: asked to move to (3500, 200). It was last seen at (5052, 1959), 900 x 700 points",
            "Notes, window 1: the request took 0.012 seconds",
            "Notes, window 1: it is at (3500, 200), 900 x 700 points",
            "Notes, window 1: at the end, back in its place",
        ])
    }

    /// A program that is killed during a request leaves it in its log.
    @Test func c1_writesARequestBeforeItIsSent() throws {
        let mac = FakeParkingMac()
        mac.add(1, notes, inside)
        let log = MemoryLog()
        let logged = LoggedParkingMac(mac, log: RunLog("x", pid: 1, to: log, start: Date()))
        var before: [String] = []
        mac.onMove = { _ in before = log.lines }
        try logged.setPosition(CGPoint(x: 10, y: 20), of: 1)
        #expect(before.last?.hasSuffix("asked to move to (10, 20). Its place is not known") == true)
        #expect(log.lines.last?.contains("the request took") == true)
    }

    /// The checks before a request must not get old while the disk is slow.
    @Test(arguments: ordinary)
    func c5_waitsForTheDiskOnlyAfterAnAnswer(_ scenario: Scenario) throws {
        let outcome = try run(scenario)
        // A size is always followed by a position, without another check.
        let positions = outcome.mac.actions.count { if case .position = $0 { true } else { false } }
        #expect(positions > 0 && outcome.log.waitedOnlyAfterAnswers(positions))
    }

    /// `restore` and `gather-windows` end at once. See `LogFileTests` for the signal.
    @Test func c1_nothingIsAskedAfterAnInterruption() throws {
        let (parking, rescue) = (FakeParkingMac(), FakeMac())
        parking.add(1, notes, inside)
        rescue.add(notes, inView)
        let log = MemoryLog()
        let runLog = RunLog("x", pid: 1, to: log, start: Date())
        #expect(runLog.interrupt(signal: 2))
        #expect(throws: NoAnswer.self) { try LoggedParkingMac(parking, log: runLog).setPosition(.zero, of: 1) }
        #expect(throws: NoAnswer.self) { try LoggedMac(rescue, log: runLog, start: .now) { nil }.setPosition(.zero, of: 0) }
        #expect(parking.requestCount == 0 && rescue.requests.isEmpty)
        #expect(runLog.finish("one", status: 0) == nil)
        #expect(log.lines.count == 2 && log.lines[1].hasSuffix("  The run was INTERRUPTED by signal 2, so it has no result"))
    }

    /// Ctrl-C comes during the first look of `restore` at the displays, in the middle, or during the last one, which
    /// comes right before the file is changed.
    @Test(arguments: [0, 0.5, 1])
    func c1_anInterruptedRestoreChangesNoSavedPosition(_ part: Double) throws {
        let mac = FakeParkingMac()
        mac.add(1, notes, inside)
        var crashed: FakeParkingMac?
        mac.at(.seconds(10)) { [mac] in crashed = mac.afterCrash() }
        _ = try #require(ParkingTest(.apps(nil, putBack: false), on: mac, settings: Settings())).run()
        let first = try #require(crashed)
        let second = first.afterCrash()
        let saved = try #require(second.saved)
        let file = SettingsFile(path: "/no/such/file")
        var looks = 0
        first.onReadings = { looks += 1 }
        #expect(ParkingRestore(on: first, settings: file).run().status == 0 && first.saved == nil)

        let log = RunLog("x", pid: 1, to: MemoryLog(), start: Date())
        var left = Int(Double(looks - 1) * part)
        second.onReadings = {
            if left == 0 { _ = log.interrupt(signal: 2) }
            left -= 1
        }
        _ = ParkingRestore(on: LoggedParkingMac(second, log: log), settings: file).run()
        #expect(log.wasInterrupted && second.saved == saved && second.setAside == nil)
    }

    @Test func c1_eitherTheEndOrTheInterruptionWins() {
        let mac = FakeParkingMac()
        mac.saved = Data("a".utf8)
        let (memory, other) = (MemoryLog(), FakeParkingMac())
        let ending = RunLog("x", pid: 1, to: memory, start: Date())
        #expect(LoggedParkingMac(mac, log: ending).deleteSaved() == .done && mac.saved == nil)
        // Too late: the end goes on, and writes its result.
        #expect(!ending.interrupt(signal: 2) && !ending.wasInterrupted)
        #expect(ending.finish("one", status: 0) == nil)
        #expect(memory.text.hasSuffix("Result, with exit status 0:\none\n") && !memory.text.contains("INTERRUPTED"))
        // Everything is written, so a signal ends a program that waits for a reader of its output.
        #expect(ending.interrupt(signal: 2))

        other.saved = Data("b".utf8)
        let interrupted = RunLog("x", pid: 1, to: MemoryLog(), start: Date())
        // The first signal ends the program, once its line is written.
        #expect(interrupted.interrupt(signal: 2) && !interrupted.interrupt(signal: 15))
        let logged = LoggedParkingMac(other, log: interrupted)
        #expect(logged.save(Data()) == .failed && logged.deleteSaved() == .failed && logged.setSavedAside().change == .failed)
        #expect(other.saved == Data("b".utf8) && other.setAside == nil)
    }

    /// Any application can report such a place.
    @Test func c5_aHugeCoordinateStopsNoRescue() throws {
        let mac = FakeMac()
        mac.add(notes, rect(1e20, 200, 800, 600))
        let log = MemoryLog()
        let logged = LoggedMac(mac, log: RunLog("x", pid: 1, to: log, start: Date()), start: .now) { nil }
        var limits = Limits(Settings())
        limits.settle = .zero
        #expect(Gather(GatherOptions(), limits: limits, start: .now).run(on: logged).status == 0)
        #expect(log.text.contains("It was last seen at (1e+20, 200), 800 x 600 points"))
        #expect([CGFloat.infinity, -.infinity, .nan, 1e300, -0.0, 1.5].map(\.text) == ["inf", "-inf", "nan", "1e+300", "0", "1.5"])
    }

    @Test func c1_gatherWindowsLogsAMissingAnswer() throws {
        let mac = FakeMac(behaviors: [1: .givesNoAnswerWhenMoved])
        mac.add(notes, lost)
        let log = MemoryLog()
        let logged = LoggedMac(mac, log: RunLog("x", pid: 1, to: log, start: Date()), start: .now) { nil }
        #expect(Gather(GatherOptions(), limits: Limits(Settings()), start: .now).run(on: logged).status == 1)
        #expect(log.lines.count { $0.contains("Notes, window 1000: NO ANSWER after 0.") } == 1)
        #expect(!log.text.contains("the request took"))
    }

    @Test func c1_hasTheResultAfterCtrlC() throws {
        let outcome = try run(Scenario(name: "") { mac in
            mac.add(1, notes, Self.inside)
            mac.at(.seconds(10)) { [mac] in mac.stopWasRequested = true }
        })
        #expect(outcome.log.text.contains("Asked to stop"))
        #expect(outcome.log.text.contains("The test was stopped early.") && outcome.report.status == 2)
    }

    @Test func c1_saysThatAnApplicationDidNotAnswer() throws {
        let outcome = try run(Scenario(name: "") { mac in
            mac.add(1, notes, Self.inside)
            mac.stuckWindows = [1]
        })
        #expect(outcome.log.text.contains("Notes, window 1: NO ANSWER after 5.000 seconds"))
        #expect(outcome.log.text.contains("Notes, window 1: at the end, "))
    }

    @Test func c1_gatherWindowsLogsToo() throws {
        let mac = FakeMac(behaviors: [1: .shrinksWhenMoved])
        mac.add(notes, lost)
        mac.add(safari, inView)
        let log = MemoryLog()
        let runLog = RunLog("gather-windows", pid: 1, to: log, start: Date())
        // The owner clicked half a second ago all the time, as while dragging.
        let logged = LoggedMac(mac, log: runLog, start: .now - .seconds(1)) { .milliseconds(500) }
        var limits = Limits(Settings())
        limits.settle = .zero
        let report = Gather(GatherOptions(), limits: limits, start: .now).run(on: logged)
        #expect(runLog.finish(report.text, status: report.status) == nil)
        let requests = log.lines.filter { $0.contains(": asked to ") }
        #expect(requests.count == mac.requests.count && requests.allSatisfy { $0.contains("Notes, window 1000: asked to ") })
        #expect(requests.first?.hasSuffix("It was last seen at (5051, 200), 800 x 600 points") == true)
        #expect(log.lines.count { $0.contains("the request took") } == mac.requests.count)
        #expect(log.waitedOnlyAfterAnswers(mac.requests.count { if case .position = $0 { true } else { false } }))
        #expect(log.text.contains("Notes, window 1000: it is at (0, 30), 400 x 300 points"))
        #expect(log.text.contains("  A click or a key press\n"))
        #expect(log.text.hasSuffix("Result, with exit status \(report.status):\n\(report.text)\n"))
        // The six cases are those of parktest.
        #expect(!log.text.lowercased().contains("known case"))
    }

    @Test func c1_onlyACommandThatCanMoveAWindowHasALog() throws {
        for command in [ParkingCommand.plan, .settings, .log] { #expect(command.logTitle == nil) }
        #expect(ParkingCommand.own(putBack: true, hold: 5).logTitle == "parktest own --hold 5 --put-back")
        #expect(ParkingCommand.apps(nil, putBack: false).logTitle == "parktest apps --all")
        #expect(ParkingCommand.fightsBack(putBack: false).logTitle == "parktest fights-back")
        #expect(ParkingCommand.reopens(putBack: false).logTitle == "parktest reopens")
        #expect(ParkingCommand.restore.logTitle == "parktest restore")
        #expect(try GatherOptions(["--all", "--force"]).logTitle == "gather-windows --all --force")
    }

    // MARK: 2

    private func expectOnly(_ start: String, _ parts: [String], _ outcome: Outcome) {
        #expect(outcome.cases.count == 1, "\(outcome.log.text)")
        let line = outcome.cases.first ?? ""
        #expect(line.contains(start), "\(line)")
        for part in parts { #expect(line.contains(part), "\(line)") }
        #expect(!outcome.log.text.contains("No known case was seen"))
    }

    @Test func c2_case1StuckWindowsUseUpTheTime() throws {
        let outcome = try run(Scenario(name: "") { mac in
            for number in 1...12 { mac.add(number, safari, rect(200, Double(number * 30), 800, 600)) }
            mac.at(.seconds(15)) { [mac] in
                mac.stuckWindows = Set(1...8)
                mac.stopWasRequested = true
            }
        })
        #expect(outcome.mac.frame(of: 12) != rect(200, 360, 800, 600) && outcome.report.status == 1)
        expectOnly(
            "KNOWN CASE 1 could have happened: Safari did not answer for windows 1, 2, ", ["9, 10, 11, 12, which may not be stuck"],
            outcome)
    }

    @Test func c2_case1InRestore() throws {
        let outcome = try run(Scenario(name: "", killedAt: .seconds(10)) { mac in
            // Three windows that cannot be read, and then the healthy one gets no turn.
            guard var saved = mac.saved.flatMap(SavedWindows.init), let healthy = saved.windows.first(where: { $0.number == 3 })
            else { return }
            for number in 10...12 {
                mac.add(number, safari, parkingRect)
                var window = healthy
                window.number = number
                saved.windows.insert(window, at: 0)
            }
            mac.unreadableWindows = [10, 11, 12]
            mac.saved = try? saved.encoded()
        })
        #expect(outcome.report.text.contains("Still saved: Safari"), "\(outcome.report.text)")
        expectOnly("KNOWN CASE 1 could have happened: Safari did not answer for windows 10, 11, 12", ["ask for window 3,"], outcome)
    }

    @Test func c2_case2AnApplicationMovesItsWindowDuringAClick() throws {
        let outcome = try run(Scenario(name: "") { mac in
            mac.add(1, notes, Self.edge)
            mac.onRemove = { [mac] in
                mac.after(.seconds(2)) {
                    mac.lastInput = mac.awake
                    mac.windowsByNumber[1]?.frame.origin = Self.dragged
                }
            }
        })
        #expect(outcome.report.text.contains("was then moved during a click or a key press"))
        expectOnly("KNOWN CASE 2 could have happened: Notes, window 1, was back", ["to (-1900, 500)", "click or a key press"], outcome)
    }

    /// The owner drags the window, and macOS announces sleep before the next look. A key wakes the Mac.
    @Test func c2_case3BeforeSleep() throws {
        let outcome = try run(Scenario(name: "") { mac in
            mac.add(1, notes, Self.edge)
            mac.onRemove = { [mac] in
                mac.after(.milliseconds(2100)) {
                    mac.lastInput = mac.awake
                    mac.windowsByNumber[1]?.frame.origin = Self.dragged
                }
                mac.after(.milliseconds(2150)) { mac.announceSleep() }
                mac.after(.seconds(4)) {
                    mac.sleep(for: .seconds(30))
                    mac.lastInput = mac.awake
                }
            }
        })
        #expect(outcome.mac.frame(of: 1) == edge && outcome.report.status == 0, "\(outcome.report.text)")
        expectOnly(
            "KNOWN CASE 3 could have happened: Notes, window 1, moved to (-1900, 500)",
            ["shortly before the Mac slept", "was then moved back"], outcome)
    }

    /// Safari is slow to return, and Notes is back. The owner drags that, and then its display moves.
    @Test func c2_case3BeforeADisplayChange() throws {
        let outcome = try run(Self.slowReturn { mac in
            mac.lastInput = mac.awake
            mac.windowsByNumber[1]?.frame.origin = Self.dragged
            mac.move(3, to: CGPoint(x: -2160, y: -1800))
        })
        #expect(outcome.mac.frame(of: 1) == edge.offsetBy(dx: 0, dy: 90), "\(outcome.report.text)")
        expectOnly(
            "KNOWN CASE 3 could have happened: Notes, window 1, moved to (-1900, 500)",
            ["shortly before the displays changed", "was then moved back"], outcome)
    }

    @Test func c2_case3BeforeAMinimize() throws {
        let outcome = try run(Self.slowReturn { mac in
            mac.lastInput = mac.awake
            mac.windowsByNumber[1]?.frame.origin = Self.dragged
            mac.windowsByNumber[1]?.kind = .minimized
        })
        #expect(outcome.mac.windowsByNumber[1]?.frame == edge, "\(outcome.report.text)")
        expectOnly(
            "KNOWN CASE 3 could have happened: Notes, window 1, moved to (-1900, 500)",
            ["shortly before it was minimized or hidden", "was then moved back"], outcome)
    }

    /// The same as before a sleep, but the application refuses to take its window back.
    @Test func c2_case3SaysIfTheWindowDidNotGoBack() throws {
        let outcome = try run(Self.slowReturn { mac in
            mac.lastInput = mac.awake
            mac.windowsByNumber[1]?.frame.origin = Self.dragged
            mac.move(3, to: CGPoint(x: -2160, y: -1800))
            mac.ignoresMoves = [1, 3]
            mac.at(.seconds(17)) { [mac] in mac.ignoresMoves = [1] }
        })
        #expect(outcome.mac.frame(of: 1)?.origin == Self.dragged, "\(outcome.report.text)")
        expectOnly(
            "KNOWN CASE 3 could have happened: Notes, window 1, moved to (-1900, 500)",
            ["shortly before the displays changed", "was then asked to go back, but was not seen there"], outcome)
        #expect(!outcome.log.text.contains("moved back"))
    }

    /// Runs `change` when Notes is back and Safari is not.
    private nonisolated static func slowReturn(
        _ name: String = "", _ change: @escaping @MainActor @Sendable (FakeParkingMac) -> Void
    ) -> Scenario {
        Scenario(name: name) { mac in
            mac.add(1, notes, Self.edge)
            mac.add(3, safari, Self.inside)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.ignoresMoves = [3]
            }
            mac.at(.milliseconds(14_050)) { [mac] in
                #expect(mac.frame(of: 1) == Self.edge)
                change(mac)
            }
            mac.at(.seconds(17)) { [mac] in mac.ignoresMoves = [] }
        }
    }

    /// The window does not arrive at once. Meanwhile something changes, and then it gets the second request.
    private nonisolated static func changeDuringReturn(
        _ name: String = "", _ command: ParkingCommand = .apps(nil, putBack: false), window: Int = 1,
        _ change: @escaping @MainActor @Sendable (FakeParkingMac) -> Void
    ) -> Scenario {
        Scenario(name: name, command: command) { mac in
            mac.add(1, notes, Self.inside)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.ignoresMoves = [window]
                mac.onMove = { [mac] _ in
                    mac.onMove = { _ in }
                    mac.after(.milliseconds(320)) {
                        change(mac)
                        mac.ignoresMoves = []
                    }
                }
            }
        }
    }

    @Test func c2_case4ADisplayChangesBetweenTwoRequests() throws {
        let outcome = try run(Self.changeDuringReturn { $0.unplug(2) })
        expectOnly("KNOWN CASE 4: Notes, window 1: the displays changed between two requests", ["the second was still sent"], outcome)
        #expect(outcome.report.text.contains("not listed by macOS"))
    }

    /// `parktest` calls that a change of the displays too, although each one stays in its place.
    @Test func c2_case4ARefreshRateChangesBetweenTwoRequests() throws {
        let outcome = try run(Self.changeDuringReturn { $0.change(2) { $0.state.refreshRate = 30 } })
        #expect(outcome.log.lines.contains { $0.contains("The displays changed: ") && $0.contains("scale 2x, 30 Hz") })
        expectOnly("KNOWN CASE 4: Notes, window 1: the displays changed between two requests", ["the second was still sent"], outcome)
    }

    /// Two requests for a window, then a look at the displays, and then something about the displays.
    private func afterTwoRequests(looksBefore: Int = 0, _ change: (FakeParkingMac) -> Void) throws -> MemoryLog {
        let (mac, log) = (FakeParkingMac(), MemoryLog())
        mac.add(1, notes, inside)
        let logged = LoggedParkingMac(mac, log: RunLog("x", of: Settings(), pid: mac.pid, to: log, start: Date()))
        _ = logged.readings()
        logged.note(.known(1, application: "Notes", pid: 1))
        logged.note(.wanted(1, inside))
        for _ in 0..<2 {
            mac.now += .milliseconds(1)
            try logged.setPosition(inside.origin, of: 1)
        }
        for _ in 0..<looksBefore { _ = logged.readings() }
        mac.now += .milliseconds(1)
        change(mac)
        _ = logged.readings()
        return log
    }

    @Test func c3_onlyADisplayThatChangedRightThenIsACase4() throws {
        let changed = try afterTwoRequests { $0.unplug(2) }
        #expect(changed.text.contains("KNOWN CASE 4"))
        // macOS did not answer, which says nothing about the displays.
        let unlisted = try afterTwoRequests { $0.cannotListDisplays = true }
        #expect(unlisted.text.contains("macOS did not list the displays") && !unlisted.text.contains("KNOWN CASE"))
        // The look before shows that nothing had changed before the second request.
        let later = try afterTwoRequests(looksBefore: 1) { $0.unplug(2) }
        #expect(!later.text.contains("KNOWN CASE"))
    }

    @Test func c2_case4TheSpaceChangesBetweenTwoRequests() throws {
        let outcome = try run(Self.changeDuringReturn { $0.spaceChanges.append($0.awake) })
        #expect(outcome.report.status == 2, "\(outcome.report.text)")
        expectOnly(
            "KNOWN CASE 4 could have happened: Notes, window 1: macOS changed to another Space between two requests",
            ["the second was still sent"], outcome)
    }

    /// macOS reports the change only when `parktest` waits again, right after the second request.
    @Test func c2_case4AChangeThatIsReportedLate() throws {
        for isSpace in [true, false] {
            let outcome = try run(Scenario(name: "") { mac in
                mac.add(1, notes, Self.inside)
                mac.at(.seconds(10)) { [mac] in
                    mac.stopWasRequested = true
                    mac.ignoresMoves = [1]
                    var requests = 0
                    mac.onMove = { [mac] _ in
                        requests += 1
                        mac.now += .milliseconds(1)
                        guard requests == 2 else { return }
                        mac.after(.zero) {
                            if isSpace { mac.spaceChanges.append(mac.awake) } else { mac.unplug(2) }
                            // It arrives now, so no other request follows.
                            mac.windowsByNumber[1]?.frame = Self.inside
                        }
                    }
                }
            })
            expectOnly("KNOWN CASE 4 could have happened: Notes, window 1: ", ["between two requests"], outcome)
        }
    }

    /// The window shrinks on the way back, and its application takes the right size only after two seconds, or never.
    @Test(arguments: [true, false])
    func c2_case5TheSizeIsNotTakenAtOnce(_ isTakenLater: Bool) throws {
        let outcome = try run(Scenario(name: "") { mac in
            mac.add(1, notes, Self.inside)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.refusedSizes[1] = Self.inside.size
                mac.onMove = { [mac] _ in mac.windowsByNumber[1]?.frame.size = CGSize(width: 450, height: 700) }
                mac.after(.seconds(2)) {
                    mac.onMove = { _ in }
                    if isTakenLater { mac.refusedSizes = [:] }
                }
            }
        })
        #expect((outcome.mac.frame(of: 1) == inside) == isTakenLater)
        #expect(outcome.report.text.contains("On the way back, its size was 450 x 700 points"))
        expectOnly(
            "KNOWN CASE 5: Notes, window 1, came back too small", ["It was 450 x 700 points and not 900 x 700 points"], outcome)
    }

    @Test func c2_case5InRestore() throws {
        let outcome = try run(Scenario(name: "", killedAt: .seconds(10)) { mac in
            mac.windowsByNumber[3]?.frame.size = CGSize(width: 450, height: 700)
            mac.refusedSizes[3] = Self.inside.size
        })
        #expect(outcome.report.text.contains("It did not go back"))
        expectOnly("KNOWN CASE 5: Safari, window 3, came back too small", ["450 x 700 points"], outcome)
    }

    /// Each window takes 5 milliseconds to read, so one look at 200 takes a second.
    @Test func c2_case6TheWatchIsSlow() throws {
        let outcome = try run(Scenario(name: "") { mac in
            mac.add(1, notes, Self.edge)
            for number in 2...200 { mac.add(number, notes, Self.inside) }
            mac.onRemove = { [mac] in mac.onLook = { [mac] _ in mac.now += .milliseconds(5) } }
        })
        expectOnly("KNOWN CASE 6: the watch for late moves was slow", ["all 200 windows took 1.000 seconds"], outcome)
    }

    /// Sleep ends the first watch, and a look in the second one takes longer.
    @Test func c2_case6GivesTheLongestLookOfTheWholeRun() throws {
        let outcome = try run(Scenario(name: "") { mac in
            mac.add(1, notes, Self.edge)
            mac.add(3, safari, Self.inside)
            mac.onRemove = { [mac] in
                mac.onLook = { [mac] _ in mac.now += .milliseconds(400) }
                mac.after(.seconds(5)) {
                    mac.sleep(for: .seconds(30))
                    mac.onLook = { [mac] _ in mac.now += .milliseconds(800) }
                }
            }
        })
        #expect(outcome.log.lines.count { $0.contains("Watched for late moves") } == 2, "\(outcome.log.text)")
        expectOnly("KNOWN CASE 6: the watch for late moves was slow", ["all 2 windows took 1.600 seconds"], outcome)
    }

    @Test func c2_case6InRestore() throws {
        let outcome = try run(Scenario(name: "", killedAt: .seconds(10)) { mac in
            mac.onSay = { [mac] text in
                if text.contains("Watching") { mac.onLook = { [mac] _ in mac.now += .milliseconds(400) } }
            }
        })
        expectOnly("KNOWN CASE 6: the watch for late moves was slow", ["all 2 windows took 0.800 seconds"], outcome)
    }

    // MARK: 3

    nonisolated static let ordinary: [Scenario] = [
        Scenario(name: "own", command: .own(putBack: false)) { _ in },
        Scenario(name: "fights-back", command: .fightsBack(putBack: false)) { mac in
            mac.after(.seconds(5)) { [mac] in mac.spaceChanges.append(mac.awake) }
        },
        Scenario(name: "own, and the owner drags a test window", command: .own(putBack: false)) { mac in
            mac.onRemove = { [mac] in
                mac.after(.milliseconds(200)) {
                    mac.lastInput = mac.awake
                    mac.windowsByNumber[500]?.frame.origin = dragged
                }
            }
        },
        changeDuringReturn("own, and the Space changes between two requests", .own(putBack: false), window: 500) {
            $0.spaceChanges.append($0.awake)
        },
        Scenario(name: "restore, and the application lists the window after the Space changed", killedAt: .seconds(10)) { mac in
            mac.ignoresMoves = [3]
            mac.onMove = { [mac] number in
                guard number == 3 else { return }
                mac.onMove = { _ in }
                mac.after(.milliseconds(320)) {
                    mac.spaceChanges.append(mac.awake)
                    mac.ignoresMoves = []
                }
            }
        },
        Scenario(name: "an application moves its window, and the owner clicks later") { mac in
            mac.add(1, notes, edge)
            mac.add(2, notes, inside)
            mac.onRemove = { [mac] in
                mac.after(.seconds(2)) { mac.windowsByNumber[2]?.frame.origin = CGPoint(x: 3400, y: 900) }
                mac.after(.seconds(4)) { mac.lastInput = mac.awake }
            }
        },
        slowReturn("a slow application hides its window late, and a display changes") { mac in
            let hidden = mac.actions.lazy.compactMap { if case .position(1, let place) = $0 { place } else { nil } }.first
            mac.lastInput = mac.awake
            mac.windowsByNumber[1]?.frame.origin = hidden ?? .zero
            mac.move(3, to: CGPoint(x: -2160, y: -1800))
        },
        Scenario(name: "one window is stuck, and another refuses to move") { mac in
            mac.add(1, notes, inside)
            mac.add(2, notes, inside)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                (mac.stuckWindows, mac.ignoresMoves) = ([1], [2])
            }
        },
        Scenario(name: "a size that is corrected before the window is in its place, and changes later") { mac in
            mac.add(1, notes, inside)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.ignoresMoves = [1]
                mac.onMove = { [mac] _ in
                    mac.onMove = { _ in }
                    mac.windowsByNumber[1]?.frame.size = CGSize(width: 450, height: 350)
                    mac.onResize = { [mac] _ in
                        mac.onResize = { _ in }
                        mac.after(.milliseconds(200)) {
                            mac.windowsByNumber[1]?.frame.size = CGSize(width: 800, height: 500)
                            mac.ignoresMoves = []
                        }
                    }
                }
            }
        },
        Scenario(name: "a size that is corrected, and the application changes it later") { mac in
            mac.add(1, notes, edge)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.onMove = { [mac] _ in
                    mac.onMove = { _ in }
                    mac.windowsByNumber[1]?.frame.size = CGSize(width: 450, height: 350)
                }
            }
            mac.onRemove = { [mac] in
                mac.after(.seconds(3)) { mac.windowsByNumber[1]?.frame.size = CGSize(width: 800, height: 500) }
            }
        },
        Scenario(name: "reopens", command: .reopens(putBack: false)) { _ in },
        Scenario(name: "windows of two applications") { mac in
            mac.add(1, notes, edge)
            mac.add(3, safari, inside)
        },
        Scenario(name: "many windows") { mac in
            mac.add(1, notes, edge)
            for number in 2...40 { mac.add(number, number % 2 == 0 ? notes : safari, inside) }
            // As slow as 200 windows that take half a millisecond each.
            mac.onRemove = { [mac] in mac.onLook = { [mac] _ in mac.now += .microseconds(2500) } }
        },
        Scenario(name: "a size that is corrected at the first request") { mac in
            mac.add(1, notes, inside)
            mac.after(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.onMove = { [mac] _ in
                    mac.onMove = { _ in }
                    mac.windowsByNumber[1]?.frame.size = CGSize(width: 450, height: 350)
                }
            }
        },
        Scenario(name: "macOS moves windows during sleep, and a key wakes the Mac") { mac in
            mac.add(1, notes, edge)
            mac.onRemove = { [mac] in
                mac.after(.seconds(2)) {
                    mac.sleep(for: .seconds(30))
                    mac.windowsByNumber[1]?.frame.origin = dragged
                    mac.lastInput = mac.awake + .milliseconds(20)
                    // The displays come and go after the key.
                    mac.after(.seconds(1)) { mac.move(2, to: CGPoint(x: 100, y: -1890)) }
                    mac.after(.seconds(2)) { mac.move(2, to: CGPoint(x: 0, y: -1890)) }
                }
            }
        },
        Scenario(name: "the owner chooses Sleep, and the window stays") { mac in
            mac.add(1, notes, edge)
            mac.onRemove = { [mac] in
                mac.after(.seconds(2)) {
                    mac.lastInput = mac.awake
                    mac.announceSleep()
                }
                mac.after(.seconds(4)) { mac.sleep(for: .seconds(30)) }
            }
        },
        Scenario(name: "a window moves together with its display") { mac in
            mac.add(1, notes, inside)
            mac.add(3, safari, edge)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.ignoresMoves = [3]
            }
            mac.at(.milliseconds(14_050)) { [mac] in
                mac.moveByHand(4, to: CGPoint(x: 3360, y: -500))
                mac.windowsByNumber[1]?.frame.origin.y += 579
            }
            mac.at(.seconds(17)) { [mac] in mac.ignoresMoves = [] }
        },
        Scenario(name: "the same, and the window then goes to the main display") { mac in
            // On two displays, so that less of it shows once one of them has moved.
            mac.add(1, notes, rect(3200, 200, 900, 700))
            mac.add(3, safari, edge)
            mac.at(.seconds(10)) { [mac] in
                mac.stopWasRequested = true
                mac.ignoresMoves = [3]
            }
            mac.at(.milliseconds(14_050)) { [mac] in
                mac.moveByHand(4, to: CGPoint(x: 3360, y: 1000))
                mac.windowsByNumber[1]?.frame.origin.y += 2079
            }
            mac.at(.seconds(17)) { [mac] in mac.ignoresMoves = [] }
        },
        Scenario(name: "the owner minimizes a window that is back") { mac in
            mac.add(1, notes, edge)
            mac.onRemove = { [mac] in
                mac.after(.seconds(2)) {
                    mac.lastInput = mac.awake
                    mac.windowsByNumber[1]?.kind = .minimized
                }
            }
        },
        Scenario(name: "the owner clicks and types") { mac in
            mac.add(1, notes, edge)
            mac.add(3, safari, inside)
            for tenth in 0..<400 { mac.after(.milliseconds(tenth * 100)) { [mac] in mac.lastInput = mac.awake } }
        },
        Scenario(name: "macOS moves a window late") { mac in
            mac.add(1, notes, edge)
            mac.onRemove = { [mac] in
                mac.after(.seconds(4)) { mac.windowsByNumber[1]?.frame.origin.x = -2160 }
            }
        },
        Scenario(name: "an application is frozen") { mac in
            for number in 1...6 { mac.add(number, notes, inside) }
            mac.add(7, safari, inside)
            mac.after(.seconds(10)) { [mac] in mac.frozenUntil[1] = .seconds(1000) }
        },
        Scenario(name: "the Space and a display change while the windows are hidden") { mac in
            mac.add(1, notes, inside)
            mac.after(.seconds(8)) { [mac] in mac.spaceChanges.append(mac.awake) }
            mac.after(.seconds(9)) { [mac] in mac.unplug(2) }
        },
        Scenario(name: "Ctrl-C") { mac in
            mac.add(1, notes, edge)
            mac.after(.seconds(6)) { [mac] in mac.stopWasRequested = true }
        },
        Scenario(name: "restore", killedAt: .seconds(10)) { _ in },
        Scenario(name: "restore, and the Mac sleeps", killedAt: .seconds(10)) { mac in
            mac.after(.seconds(8)) { [mac] in
                mac.sleep(for: .seconds(30))
                mac.windowsByNumber[1]?.frame.origin = dragged
                mac.lastInput = mac.awake + .milliseconds(20)
            }
        },
    ]

    @Test(arguments: ordinary)
    func c3_namesNoCaseInAnOrdinaryRun(_ scenario: Scenario) throws {
        let outcome = try run(scenario)
        #expect(outcome.cases == [], "\(outcome.log.text)")
        #expect(outcome.log.lines.contains("No known case was seen."))
        // Otherwise this case tests nothing.
        #expect(outcome.mac.requestCount > 0)
    }

    // MARK: 4

    @Test(arguments: ordinary)
    func c4_hasNoTitleAndOnlyTheTimeOfAClick(_ scenario: Scenario) throws {
        let outcome = try run(scenario)
        // The title of the windows of `parktest own`.
        #expect(!outcome.log.text.contains("parktest: test window"))
        // The printed result can speak of a click too.
        let events = outcome.log.lines.prefix { !$0.hasPrefix("Result, with exit status") }
        let inputs = events.filter { $0.contains("click or a key press") && !$0.contains("Printed: ") }
        for line in inputs { #expect(line.wholeMatch(of: /[0-9]{2}:[0-9]{2}:[0-9]{2}  A click or a key press/) != nil, "\(line)") }
        // Not every key by itself.
        #expect(Set(inputs).count == inputs.count)
        if scenario.name.contains("types") { #expect((10...45).contains(inputs.count)) }
    }

    @Test func c4_aNameCannotLookLikeAnotherLine() throws {
        let outcome = try run(Scenario(name: "", command: .apps(["id"], putBack: false)) { mac in
            let odd = app(1, "Odd\nKNOWN CASE 3\u{1B}[31m", id: "id")
            mac.applications = [odd]
            mac.add(1, odd, Self.inside)
        })
        #expect(outcome.log.text.contains("Odd KNOWN CASE 3 [31m, window 1: asked to move"))
        #expect(!outcome.log.text.contains("\u{1B}"))
    }

    // MARK: 5

    /// The log may only watch.
    @Test(arguments: ordinary)
    func c5_changesNothingInARun(_ scenario: Scenario) throws {
        let (logged, plain) = (try run(scenario), try run(scenario, isLogged: false))
        #expect(logged.mac.actions == plain.mac.actions && logged.mac.actionTimes == plain.mac.actionTimes)
        #expect(logged.mac.messages == plain.mac.messages && logged.mac.now == plain.mac.now)
        #expect(logged.report == plain.report && logged.mac.saved == plain.mac.saved)
    }

    @Test func c5_saysOnceThatThereIsNoLog() {
        let log = RunLog("x", pid: 1, to: MemoryLog(problem: "There is no log"), start: Date())
        #expect(log.finish("one", status: 0) == "There is no log")
        #expect(log.finish("two", status: 0) == nil)
    }

    /// A thread that `gather-windows` left behind can still get an answer after the result.
    @Test func c1_nothingComesAfterTheResult() {
        let memory = MemoryLog()
        let log = RunLog("x", pid: 1, to: memory, start: Date())
        _ = log.finish("one", status: 0)
        log.add(.input, at: .zero, onTheWall: .zero)
        #expect(memory.text.hasSuffix("Result, with exit status 0:\none\n"))
    }
}

private let parkingRect = rect(5072, 1979, 800, 600)
