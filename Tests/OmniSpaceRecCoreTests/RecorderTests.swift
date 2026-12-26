import Foundation
import Testing
@testable import OmniSpaceRecCore

/// Drives the recorder with a fake clock. Nothing here sleeps.
@Suite struct RecorderTests {
    let time = FakeClock()
    let journal = MemoryJournal()
    let snapshots: ScriptedSnapshots
    let recorder: Recorder

    init() {
        snapshots = ScriptedSnapshots(time)
        recorder = Recorder(clock: time.clock, snapshots: snapshots, journal: journal,
                            facts: { .init(bundleId: "works.summitcode.omnispacewm", version: .init(version: "0.9.6", protocolVersion: 25)) })
        recorder.start()
        recorder.tick()
    }

    /// Moves time in 10 ms steps, as a real loop would wake.
    func run(_ ms: Int64, events: Bool = false) {
        for _ in 0..<(ms / 10) {
            time.advance(10)
            if events { recorder.handle(.event) }
            recorder.tick()
        }
    }

    @Test func startsWithFactsAndAFullSnapshot() {
        #expect(journal.kinds == [.start, .snapshot])
        #expect(journal.records[0].omniwmVersion == "0.9.6" && journal.records[0].protocolVersion == 25)
    }

    @Test func heartbeatEverySixtySecondsIsAnEmptyDiff() {
        run(59_990)
        #expect(snapshots.taken == 1)
        run(10)
        #expect(journal.kinds == [.start, .snapshot, .diff])
        #expect(journal.records[2].diff?.changedWindows == nil && journal.records[2].diff?.displays == nil)
    }

    @Test func debouncesAnIsolatedEvent() {
        run(5000)
        recorder.handle(.event)
        run(240)
        #expect(snapshots.taken == 1)
        run(10)
        #expect(snapshots.taken == 2)
        run(5000)
        #expect(snapshots.taken == 2)
    }

    @Test func limitsAStreamOfEventsToOneSnapshotASecond() {
        run(10_000, events: true)
        // Once a second, plus the debounce measured from the first event after each snapshot.
        #expect((8...11).contains(snapshots.taken))
    }

    @Test func followsUpUntilAnAnomalyIsConfirmedOnce() {
        run(10_000)
        snapshots.set([Synthetic.window(1, workspace: "2", hidden: "workspace-inactive")])
        recorder.handle(.event)
        run(20_000)
        let anomalies = journal.records.filter { $0.kind == .anomaly }
        #expect(anomalies.count == 1 && anomalies[0].anomaly?.kind == .leaked)
        #expect(anomalies[0].firstSeen == FakeClock.epoch + 10_250)
        #expect(snapshots.taken == 5, "first, event, and three follow-ups")
    }

    /// A fault appears together with a suppressing condition that ends after `endsAfter`, and OmniSpaceWM sends one event, then none.
    @Test(arguments: [("display change", 5000, 4000), ("space change", 2000, 4000), ("Mission Control", 7000, 6000),
                      ("locked", 40_000, 20_000), ("displays asleep", 40_000, 20_000)] as [(String, Int64, Int64)])
    func findsAFaultThatOutlastsSuppression(condition: String, endsAfter: Int64, within: Int64) throws {
        run(10_000)
        let changed = time.ms
        snapshots.set(conditions: { now in
            let isOver = now - changed >= endsAfter
            return switch condition {
            case "display change": Conditions(msSinceDisplayChange: now - changed)
            case "space change": Conditions(msSinceSpaceChange: now - changed)
            case "Mission Control": Conditions(missionControl: !isOver)
            case "locked": Conditions(screenLocked: !isOver)
            default: Conditions(displaysAsleep: !isOver)
            }
        })
        snapshots.set([Synthetic.window(1, workspace: "2", hidden: "workspace-inactive")])
        recorder.handle(.event)
        run(endsAfter)
        #expect(!journal.kinds.contains(.anomaly))
        run(within)
        let anomaly = try #require(journal.records.first { $0.kind == .anomaly })
        #expect(anomaly.anomaly?.kind == .leaked)
        #expect(try #require(anomaly.firstSeen) >= FakeClock.epoch + changed + endsAfter)
    }

    @Test func looksAgainOnceWhenAChangeHasSettled() {
        snapshots.set(conditions: { Conditions(msSinceDisplayChange: $0 - 10_000) })
        run(10_000)
        recorder.handle(.event)
        run(40_000)
        #expect(snapshots.taken == 3, "first, event, and one when the settle time ended")
    }

    @Test func rechecksSlowlyWhileLocked() {
        run(10_000)
        snapshots.set(conditions: { _ in Conditions(screenLocked: true) })
        recorder.handle(.event)
        run(150_000)
        #expect((8...13).contains(snapshots.taken))
    }

    @Test func fullSnapshotEveryThirtyMinutes() {
        for _ in 0..<31 {
            time.advance(60_000)
            recorder.tick()
        }
        #expect(journal.kinds.filter { $0 == .snapshot }.count == 2)
        #expect(journal.kinds.firstIndex(of: .gap) == nil)
    }

    @Test(arguments: [true, false]) func newBaseAfterForeignWriteOrRotation(rotated: Bool) {
        journal.reportNext(rotated: rotated, foreignWrite: !rotated)
        run(60_000)
        #expect(journal.kinds == [.start, .snapshot, .diff, .snapshot])
        run(60_000)
        #expect(journal.kinds.last == .diff)
    }

    @Test func recordsAGapWhenOmniSpaceWMRestarts() {
        run(5000)
        recorder.handle(.disconnected(.transport))
        run(1000)
        recorder.handle(.disconnected(.transport))
        recorder.handle(.disconnected(.notRunning))
        run(1000)
        recorder.handle(.connected)
        recorder.tick()
        #expect(journal.kinds == [.start, .snapshot, .gap, .gap, .gap, .snapshot])
        let gaps = journal.records.filter { $0.kind == .gap }
        #expect(gaps.map(\.reason) == ["transport_failure", "omniwm_not_running", "omniwm_not_running"])
        #expect(gaps[0].from == FakeClock.epoch + 20 && gaps[0].to == FakeClock.epoch + 5000)
        #expect(gaps[2].from == FakeClock.epoch + 5000 && gaps[2].to == FakeClock.epoch + 7000)
    }

    @Test func recordsAGapAfterSleep() {
        time.advance(3_600_000)
        recorder.tick()
        #expect(journal.kinds == [.start, .snapshot, .gap, .snapshot])
        #expect(journal.records[2].reason == "recorder_paused")
    }

    @Test func survivesJournalFailure() {
        journal.failNext(true)
        run(60_000)
        journal.failNext(false)
        run(60_000)
        #expect(journal.kinds == [.start, .snapshot, .snapshot], "readers missed a state, so a diff would not apply")
    }

    @Test func stoppingWritesAGapAndNoHalfSnapshot() {
        recorder.finish()
        #expect(journal.records.last?.reason == "recorder_stopped")
        let stopped = Recorder(clock: time.clock, snapshots: snapshots, journal: journal, facts: { .init() }, isStopping: { true })
        let before = journal.records.count
        stopped.tick()
        #expect(journal.records.count == before)
    }
}

@Suite struct SubscriptionSupervisorTests {
    /// Runs until the given number of delays has been requested. The delays themselves are only recorded.
    func run(_ locator: any OmniSpaceLocating, _ runner: any ProcessRunning, attempts: Int) -> (delays: [Int], inputs: [RecorderInput], logs: Int) {
        let cancel = Cancellation()
        var delays: [Int] = [], inputs: [RecorderInput] = [], logs = 0
        SubscriptionSupervisor(locator: locator, runner: runner, cancel: cancel, uptime: { 0 }, sleep: {
            delays.append($0)
            if delays.count == attempts { cancel.cancel() }
        }, log: { _ in logs += 1 }, post: { inputs.append($0) }).run()
        return (delays, inputs, logs)
    }

    @Test func backsOffWhileOmniSpaceWMIsNotRunning() {
        let result = run(NothingRunning(), ScriptedRunner { _ in .exited(0) }, attempts: 7)
        #expect(result.delays == [1000, 2000, 4000, 8000, 16000, 30000, 30000])
        #expect(result.inputs == Array(repeating: .disconnected(.notRunning), count: 7))
    }

    @Test(arguments: [("rejected", OmniSpaceFailure.rejected, 1000), ("mismatch", .protocolMismatch, 1000), ("unauthorized", .unauthorized, 1000),
                      ("down", .transport, 1000), ("invalid", .invalidArguments, 30_000)])
    func handlesEveryExitCode(mode: String, failure: OmniSpaceFailure, delay: Int) throws {
        let result = run(try FakeCLI(mode: mode), ChildProcessRunner(), attempts: 1)
        #expect(result.delays == [delay] && result.inputs == [.disconnected(failure)])
        #expect(result.logs == (failure == .invalidArguments ? 1 : 0))
    }

    @Test func reconnectsAfterOmniSpaceWMStops() throws {
        let fake = try FakeCLI()
        try fake.setUp(false) // The subscription is accepted and then drops at once.
        let result = run(fake, ChildProcessRunner(), attempts: 2)
        #expect(result.inputs == [.connected, .disconnected(.transport), .connected, .disconnected(.transport)])
        #expect(result.delays == [1000, 2000], "a connection that drops at once must keep backing off")
        #expect(fake.calls == Array(repeating: OmniSpaceClient.subscription.joined(separator: " "), count: 2))
    }

    @Test func backoffStartsOverAfterALastingConnection() {
        var backoff = Backoff()
        _ = backoff.delay(after: .transport, connectedForMs: nil)
        #expect(backoff.delay(after: .transport, connectedForMs: 100) == 2000)
        #expect(backoff.delay(after: .transport, connectedForMs: 60_000) == 1000)
    }
}
