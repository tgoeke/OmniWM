import CoreGraphics
import Testing
@testable import OmniparkCore

private func display(_ name: String, _ bounds: CGRect, hz: Double = 60) -> DisplayState {
    DisplayState(uuid: "id-\(name)", name: name, bounds: bounds, pixelWidth: Int(bounds.width) * 2, pixelHeight: Int(bounds.height) * 2,
                 refreshRate: hz, mode: 1)
}

@Suite struct DisplayChangeTests {
    private let before = [display("PA", Desk.pa), display("LG", Desk.lg)]

    @Test func sameDisplaysInAnotherOrderAreUnchanged() {
        #expect(DisplayChange.between(before, before.reversed()).isEmpty)
    }

    @Test func aMoveIsMoveOnly() {
        var after = before
        after[1].bounds.origin.x += 1280
        let changes = DisplayChange.between(before, after)
        #expect(changes == [.moved("LG", from: Desk.lg.origin, to: CGPoint(x: 4640, y: -1079))])
        #expect(changes[0].isMoveOnly)
        #expect(changes[0].summary == "LG moved from (3360, -1079) to (4640, -1079)")
    }

    @Test func oneUnitCounts() {
        var after = before
        after[0].bounds.origin.y = 1
        #expect(DisplayChange.between(before, after).count == 1)
    }

    @Test(arguments: [
        { (d: inout DisplayState) in d.refreshRate = 59.94 },
        { (d: inout DisplayState) in d.pixelWidth = 100 },
        { (d: inout DisplayState) in d.mode = 2 },
        { (d: inout DisplayState) in d.rotation = 90 },
        { (d: inout DisplayState) in d.bounds.size.width = 100 },
    ] as [@Sendable (inout DisplayState) -> Void])
    func otherChangesAreNotMoveOnly(_ change: @Sendable (inout DisplayState) -> Void) {
        var after = before
        change(&after[0])
        #expect(DisplayChange.between(before, after) == [.mode("PA")])
        #expect(!DisplayChange.mode("PA").isMoveOnly)
    }

    @Test func missingAndAdded() {
        let changes = DisplayChange.between(before, [before[0], display("iPad", Desk.typeC)])
        #expect(changes == [.missing("LG"), .added("iPad")])
    }

    @Test func aRenameIsNotAChange() {
        var after = before
        after[0].name = "Other"
        #expect(DisplayChange.between(before, after).isEmpty)
    }
}

@Suite struct SettleWatchTests {
    @Test func onlyALastingProblemCounts() {
        var watch = SettleWatch(settle: 20)
        #expect(watch.observe(problem: false, asleep: false, now: 0) == .fine)
        #expect(watch.observe(problem: true, asleep: false, now: 1) == .waiting)
        #expect(watch.observe(problem: true, asleep: false, now: 20.9) == .waiting)
        #expect(watch.observe(problem: true, asleep: false, now: 21) == .lasting)
    }

    @Test func recoveryAndSleepRestartTheClock() {
        var watch = SettleWatch(settle: 20)
        _ = watch.observe(problem: true, asleep: false, now: 0)
        #expect(watch.observe(problem: false, asleep: false, now: 10) == .fine)
        #expect(watch.observe(problem: true, asleep: false, now: 19) == .waiting)
        #expect(watch.observe(problem: true, asleep: true, now: 100) == .waiting)
        #expect(watch.observe(problem: true, asleep: false, now: 101) == .waiting)
        #expect(watch.observe(problem: true, asleep: false, now: 121) == .lasting)
    }
}

@Suite struct SettleGateTests {
    private let before = [display("PA", Desk.pa), display("LG", Desk.lg)]

    /// Uptime and wall time together, as when the Mac is awake.
    private func observe(_ gate: inout SettleGate, _ displays: [DisplayState], at time: Double, slept: Double = 0, asleep: Bool = false) {
        gate.observe(displays, asleep: asleep, uptime: time, wall: 1000 + time + slept)
    }

    @Test func aNormalWatchEndsOnTime() {
        var gate = SettleGate(before: before)
        for t in 0...19 { observe(&gate, before, at: Double(t)) }
        #expect(!gate.mayEndWatch(elapsed: 19, of: 20))
        #expect(gate.mayEndWatch(elapsed: 20, of: 20))
    }

    /// The review's case: a 10-minute hold, 15 minutes of sleep, a maintenance wake, then displays that return one at a time.
    @Test func aSleepLongerThanTheHoldDoesNotEndTheWatchAtWake() {
        var gate = SettleGate(before: before)
        for t in 0...60 { observe(&gate, before, at: Double(t)) }
        #expect(gate.isSettled)
        let slept = 900.0
        func mayEnd(_ t: Double, _ displays: [DisplayState], asleep: Bool = false) -> Bool {
            observe(&gate, displays, at: t, slept: slept, asleep: asleep)
            return gate.mayEndWatch(elapsed: t + slept, of: 620)
        }
        #expect(!mayEnd(61, before)) // right after the wake, before macOS notices what is missing
        for t in 62...80 { #expect(!mayEnd(Double(t), before, asleep: true)) }
        for t in 81...95 { #expect(!mayEnd(Double(t), [before[0]])) } // steady, but a display is missing
        #expect(!mayEnd(96, before))
        #expect(!mayEnd(98, before))
        #expect(mayEnd(99, before))
    }

    @Test func aDifferentSetOfDisplaysHasToHoldForLonger() {
        var gate = SettleGate(before: before)
        observe(&gate, [before[0]], at: 0)
        observe(&gate, [before[0]], at: 9)
        #expect(!gate.isSettled)
        observe(&gate, [before[0]], at: 10)
        #expect(gate.isSettled && !gate.isMatching)
        observe(&gate, before, at: 11) // a change starts it again
        #expect(!gate.isSettled)
    }

    @Test func noDisplaysAreNeverSettled() {
        var gate = SettleGate(before: before)
        observe(&gate, [], at: 0)
        observe(&gate, [], at: 100)
        #expect(!gate.isSettled)
    }
}
