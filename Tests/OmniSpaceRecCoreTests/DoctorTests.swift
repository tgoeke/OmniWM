import Foundation
import Testing
@testable import OmniSpaceRecCore

@Suite struct DoctorTests {
    private let leak = Synthetic.window(1, hidden: "workspace-inactive")
    private let parked = Synthetic.window(1, Rect(x: 5051, y: 500, width: 800, height: 600), hidden: "workspace-inactive")

    private func report(_ records: [Record], hours: Double = 1, now: Int64) throws -> DoctorReport {
        let folder = try TemporaryFolder()
        _ = try Journal(directory: folder.journal).append(records)
        return try Doctor.report(directory: folder.journal, hours: hours, now: now)
    }

    /// One full snapshot, then diffs, as the recorder writes them.
    private func chain(_ snapshots: [Snapshot]) -> [Record] {
        [Synthetic.record(snapshots[0])] + zip(snapshots, snapshots.dropFirst()).map(Synthetic.diff)
    }

    private func recorded(_ kind: AnomalyKind = .leaked, window: Int = 1, first: Int64, t: Int64) -> Record {
        var r = Record(t: t, kind: .anomaly)
        (r.anomaly, r.firstSeen) = (Anomaly(kind: kind, windowId: window, display: "1"), first)
        return r
    }

    @Test func fixtureContainsEveryAnomalyKind() throws {
        let folder = try TemporaryFolder()
        try FileManager.default.createDirectory(at: folder.journal, withIntermediateDirectories: true)
        try Synthetic.fixture("all-anomalies.jsonl").write(to: folder.current)
        let t: Int64 = 1_800_000_000_000
        let r = try Doctor.report(directory: folder.journal, hours: 1, now: t + 51_000)
        #expect(r.counts == ["leaked": 1, "stranded": 1, "missing": 1, "wrong_display": 1, "uncovered_display": 1])
        #expect(r.exitStatus == 1)
        #expect(r.occurrences.allSatisfy { $0.firstSeen == t + 10_000 && $0.lastSeen == t + 14_000 && !$0.recordedOnly })
        #expect(r.skippedLines == 2)
        #expect(r.unusableDiffs == 0)
        #expect(r.evaluatedSnapshots == 9)
        #expect(r.gaps == [.init(from: t + 30_000, to: t + 40_000, reason: "omniwm_unavailable")])
        #expect(r.evaluatedMs == 40_000)
        let marker = try #require(r.markers.first)
        #expect(marker.anomalies.count == 5)
        #expect(marker.windowChanges == 4 && marker.workspaceSwitches == 1 && marker.evaluatedSnapshots == 6)
        let text = r.text()
        for part in ["leaked: 1", "misplaced", "TYPE-C (2)", "example.synthetic.app103", "Skipped lines: 2", "omniwm_unavailable", "hotkey"] {
            #expect(text.contains(part), "\(part)")
        }
        #expect(try JSONDecoder().decode(DoctorReport.self, from: JSONEncoder().encode(r)) == r)
    }

    @Test func exitStatusFollowsTheEvidence() throws {
        let now: Int64 = 100_000
        #expect(try report([], now: now).exitStatus == 2)
        #expect(try report([Synthetic.record(Synthetic.snapshot(now, [parked]))], now: now).exitStatus == 0)
        #expect(try report([Synthetic.record(Synthetic.snapshot(now, [leak], conditions: Conditions(screenLocked: true)))], now: now).exitStatus == 2)
        #expect(try report([Synthetic.record(Synthetic.snapshot(now, unavailable: ["windows"]))], now: now).exitStatus == 2)
        let missing = try TemporaryFolder()
        #expect(try Doctor.report(directory: missing.journal, hours: 24, now: now).exitStatus == 2)
    }

    @Test(arguments: [0, -1, .nan, .infinity, 1e12])
    func rejectsInvalidHours(hours: Double) {
        #expect(throws: DoctorError.invalidHours) { try report([], hours: hours, now: 0) }
    }

    @Test func recordedAndReplayedAnomalyCountOnce() throws {
        let t: Int64 = 1_000_000
        var records = chain([0, 1000, 2000, 3000].map { Synthetic.snapshot(t + $0, [leak]) })
        records.append(recorded(first: t, t: t + 3020))
        let r = try report(records, now: t + 4000)
        #expect(r.counts["leaked"] == 1 && r.occurrences.count == 1)
    }

    @Test func recordedAnomalyWithoutSnapshotsIsStillReported() throws {
        let r = try report([recorded(first: 1_000_000, t: 1_003_000)], now: 1_004_000)
        #expect(r.counts["leaked"] == 1 && r.exitStatus == 1)
        #expect(r.occurrences.first?.recordedOnly == true)
        #expect(r.notes.contains { $0.contains("own records") })
    }

    @Test func reportsAWindowThatWasNeverHidden() throws {
        let t: Int64 = 1_000_000
        let shown = Synthetic.window(1, workspace: "2", visible: false)
        let r = try report(chain((0...5).map { Synthetic.snapshot(t + $0 * 1000, [shown]) }), now: t + 5000)
        #expect(r.counts["leaked"] == 1 && r.exitStatus == 1)
    }

    @Test func separateOccurrencesAreGrouped() throws {
        let t: Int64 = 1_000_000
        let r = try report(chain([(0, leak), (3000, leak), (4000, parked), (5000, leak), (8000, leak)]
            .map { Synthetic.snapshot(t + $0.0, [$0.1]) }), now: t + 9000)
        #expect(r.groups.count == 1)
        #expect(r.groups.first?.occurrences == 2)
        #expect(r.groups.first?.firstSeen == t && r.groups.first?.lastSeen == t + 8000)
    }

    @Test func lastingAnomalyIsOneOccurrenceAcrossHeartbeats() throws {
        let t: Int64 = 1_000_000
        let r = try report(chain([0, 3000, 63_000, 123_000].map { Synthetic.snapshot(t + $0, [leak]) }), now: t + 124_000)
        #expect(r.occurrences.map(\.lastSeen) == [t + 123_000])
    }

    @Test func markerSummaryCoversSixtySecondsAndItsOwnSnapshot() throws {
        let t: Int64 = 1_000_000
        let states = [
            Synthetic.snapshot(t - 60_001, [Synthetic.window(9)]),
            Synthetic.snapshot(t - 60_000, [parked]),
            Synthetic.snapshot(t - 20_000, [parked], conditions: Conditions(missionControl: true)),
            Synthetic.snapshot(t - 1000, [leak]),
            Synthetic.snapshot(t + 100, [leak]),
        ]
        var records = chain(states)
        records.insert(Synthetic.mark(t), at: 4)
        let m = try #require(try report(records, now: t + 200).markers.first)
        #expect(m.evaluatedSnapshots == 3 && m.suppressedSnapshots == 1 && m.inconclusiveSnapshots == 0)
        #expect(m.anomalies.isEmpty)
        #expect(m.unconfirmed.map(\.kind) == [.leaked])
    }

    @Test func separatesSuppressedInconclusiveAndUnobservedTime() throws {
        let t: Int64 = 10_000_000
        let records = [
            Synthetic.record(Synthetic.snapshot(t, [parked])),
            Synthetic.record(Synthetic.snapshot(t + 10_000, [parked], conditions: Conditions(screenLocked: true))),
            Synthetic.record(Synthetic.snapshot(t + 30_000, unavailable: ["windows"])),
            Synthetic.gap(t + 35_000, t + 45_000),
            Synthetic.record(Synthetic.snapshot(t + 45_000, [parked])),
            // Nothing for longer than the recorder ever stays silent.
            Synthetic.record(Synthetic.snapshot(t + 245_000, [parked])),
        ]
        let r = try report(records, now: t + 246_000)
        #expect(r.evaluatedMs == 11_000)
        #expect(r.suppressedMs == ["screen_locked": 20_000])
        #expect(r.inconclusiveMs == ["unavailable_windows": 5000])
        #expect(r.gaps.map(\.reason) == ["synthetic_gap", "no_records"])
        #expect(r.gapMs == 210_000)
    }

    @Test func overlappingGapsAreNotCountedTwice() throws {
        let t: Int64 = 10_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t)), Record(t: t + 50_000, kind: .start), Synthetic.gap(t, t + 50_000),
                            Synthetic.record(Synthetic.snapshot(t + 50_000))], now: t + 50_000)
        #expect(r.gaps.count == 2 && r.gapMs == 50_000)
    }

    @Test func timeInsideAGapIsNotAlsoInconclusive() throws {
        let t: Int64 = 10_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t, unavailable: ["windows"])), Synthetic.record(Synthetic.snapshot(t + 40_000)),
                            Synthetic.gap(t, t + 41_000)], now: t + 41_000)
        #expect(r.inconclusiveMs.isEmpty && r.evaluatedMs == 0 && r.gapMs == 41_000)
    }

    @Test(arguments: [(Int64(3500), 1), (3501, 2)])
    func downtimeAfterAStopIsAGap(downtime: Int64, gaps: Int) throws {
        let t: Int64 = 10_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t)), Synthetic.gap(t, t + 1000), Record(t: t + 1000 + downtime, kind: .start)],
                           now: t + 1000 + downtime)
        #expect(r.gaps.count == gaps)
    }

    /// What the recorder writes after `mark` ran in another process: a diff from its own old state, then the same state in full.
    @Test func fullSnapshotRepeatingADiffCountsOnce() throws {
        let t: Int64 = 1_000_000
        let own = Synthetic.snapshot(t, [leak]), foreign = Synthetic.snapshot(t + 500, [leak]), next = Synthetic.snapshot(t + 1000, [leak])
        let afterMark = try report([own, foreign].map(Synthetic.record) + [Synthetic.diff(own, next), Synthetic.record(next)], now: t + 1100)
        #expect(afterMark.unusableDiffs == 0 && afterMark.evaluatedSnapshots == 3)
        let afterRotation = try report([Synthetic.record(own), Synthetic.diff(own, next), Synthetic.record(next)], now: t + 1100)
        #expect(afterRotation.unusableDiffs == 0 && afterRotation.evaluatedSnapshots == 2)
    }

    @Test func pendingAnomalyDoesNotSurviveAGap() throws {
        let t: Int64 = 1_000_000
        let r = try report([Synthetic.record(Synthetic.snapshot(t, [leak])), Synthetic.gap(t + 100, t + 2900),
                            Synthetic.record(Synthetic.snapshot(t + 3000, [leak]))], now: t + 3100)
        #expect(r.exitStatus == 0)
    }

    @Test func diffWithoutItsBaseIsSkippedUntilTheNextFullSnapshot() throws {
        let t: Int64 = 1_000_000
        let s = [0, 1000, 2000, 3000].map { Synthetic.snapshot(t + $0, [leak]) }
        // The diff to s[1] is lost, so the diff to s[2] has no base.
        let r = try report([Synthetic.record(s[0]), Synthetic.diff(s[1], s[2]), Synthetic.record(s[3])], now: t + 4000)
        #expect(r.unusableDiffs == 1 && r.evaluatedSnapshots == 2)
        #expect(r.counts["leaked"] == 1)
    }

    @Test func replayContinuesAcrossRotation() throws {
        let folder = try TemporaryFolder(), t: Int64 = 1_000_000
        let records = chain([0, 1000, 2000, 3000].map { Synthetic.snapshot(t + $0, [leak]) })
        let first = try JSONEncoder().encode(records[0]).count + 10
        let journal = try Journal(directory: folder.journal, maxBytes: first)
        _ = try journal.append([records[0]])
        #expect(try journal.append(Array(records.dropFirst())).rotated)
        let r = try Doctor.report(directory: folder.journal, hours: 1, now: t + 4000)
        #expect(r.counts["leaked"] == 1 && r.unusableDiffs == 0)
    }

    @Test func periodLimitsCountsButNotState() throws {
        let hour: Int64 = 3_600_000, now = 10 * hour, start = now - hour
        // Ends before the period, and another that starts before it and lasts into it.
        let old = chain([0, 3000, 4000].map { Synthetic.snapshot(start - 100_000 + $0, [$0 == 4000 ? parked : leak]) })
        #expect(try report(old, now: now).counts["leaked"] == 0)
        let lasting = chain([-4000, -1000, 1000].map { Synthetic.snapshot(start + $0, [leak]) })
        let r = try report(lasting, now: now)
        #expect(r.counts["leaked"] == 1 && r.evaluatedSnapshots == 1)
    }

    @Test func textCannotControlTheTerminal() throws {
        let text = try report([Synthetic.mark(1000, source: "a\u{1B}[31m\u{202E}b")], now: 2000).text()
        #expect(text.contains("a[31mb"))
        #expect(!text.contains("\u{1B}"))
    }

    @Test func normalWorkspaceSwitchesProduceNoAnomaly() throws {
        let t: Int64 = 1_000_000
        // Twenty switches; each shows the leaving window over the display for one second, as an animation would.
        let snapshots = (0 ..< 60).map { i in
            Synthetic.snapshot(t + Int64(i) * 1000, [i % 3 == 0 ? leak : parked])
        }
        #expect(try report(chain(snapshots), now: t + 60_000).exitStatus == 0)
    }
}
