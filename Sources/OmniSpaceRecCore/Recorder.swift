import Foundation

/// Decides when to take snapshots and what to journal.
///
/// It never sleeps and starts no threads. The caller delivers inputs with `handle`, and calls `tick` at or after
/// `nextDue`. All time comes from `clock`, so tests drive it step by step.
public final class Recorder {
    static let debounceMs: Int64 = 250
    static let minimumIntervalMs: Int64 = 1000
    static let heartbeatMs: Int64 = 60_000
    static let fullIntervalMs: Int64 = 30 * 60_000
    /// A heartbeat this late means that nothing was observed, usually because the Mac slept.
    static let missedAfterMs: Int64 = 90_000

    /// What is known about the running OmniSpaceWM, for the `start` record.
    public struct Facts: Equatable, Sendable {
        public var bundleId: String?
        public var version: OmniSpaceVersion?
        public init(bundleId: String? = nil, version: OmniSpaceVersion? = nil) { (self.bundleId, self.version) = (bundleId, version) }
    }

    private let clock: RecorderClock
    private let snapshots: any SnapshotTaking
    private let journal: any JournalAppending
    private let facts: () -> Facts
    private let isStopping: () -> Bool
    private let log: (String) -> Void

    private var evaluator = AnomalyEvaluator()
    private var recordedFacts = Facts()
    /// The state a reader of the journal has reached. nil means that the next record must be a full snapshot.
    private var journaled: Snapshot?
    private var lastFullAt: Int64 = 0
    private var lastObservedWall: Int64?
    private var lastSnapshotAt: Int64?
    private var hintAt: Int64?
    /// Earliest uptime at which to look again although nothing may have changed.
    private var followUpAt: Int64?
    private var isUrgent = true
    private var outage: (from: Int64, reason: OmniSpaceFailure)?
    private var journalFailing = false

    public init(clock: RecorderClock, snapshots: any SnapshotTaking, journal: any JournalAppending, facts: @escaping () -> Facts,
                isStopping: @escaping () -> Bool = { false }, log: @escaping (String) -> Void = { _ in }) {
        (self.clock, self.snapshots, self.journal) = (clock, snapshots, journal)
        (self.facts, self.isStopping, self.log) = (facts, isStopping, log)
    }

    /// Uptime at which `tick` has work to do.
    public var nextDue: Int64 {
        guard !isUrgent, let last = lastSnapshotAt else { return .min }
        var due = last + Self.heartbeatMs
        if let hintAt { due = min(due, max(hintAt + Self.debounceMs, last + Self.minimumIntervalMs)) }
        if let followUpAt { due = min(due, max(followUpAt, last + Self.minimumIntervalMs)) }
        return due
    }

    public func start() {
        recordedFacts = facts()
        append([startRecord()])
    }

    public func handle(_ input: RecorderInput) {
        switch input {
        case .event:
            // The debounce is not extended by later events, so a steady stream cannot postpone the snapshot forever.
            hintAt = hintAt ?? clock.uptime()
        case .disconnected(let reason):
            // One record per outage and reason, not one per failed attempt.
            guard outage?.reason != reason else { return }
            let now = clock.wall()
            append([gap(from: outage?.from ?? lastObservedWall ?? now, to: now, reason: reason.rawValue)])
            outage = (outage?.from ?? now, reason)
            breakContinuity()
        case .connected:
            var records: [Record] = []
            if let outage { records.append(gap(from: outage.from, to: clock.wall(), reason: outage.reason.rawValue)) }
            let current = facts()
            // The app can be replaced by another build while it is down.
            if current.version != nil, current != recordedFacts {
                recordedFacts = current
                records.append(startRecord())
            }
            if !records.isEmpty { append(records) }
            outage = nil
            breakContinuity()
            isUrgent = true
        }
    }

    public func tick() {
        guard clock.uptime() >= nextDue, !isStopping() else { return }
        let takenAt = clock.uptime()
        if let last = lastSnapshotAt, let lastObservedWall, takenAt - last > Self.missedAfterMs {
            append([gap(from: lastObservedWall, to: clock.wall(), reason: "recorder_paused")])
            breakContinuity()
        }
        (isUrgent, followUpAt, hintAt) = (false, nil, nil)
        lastSnapshotAt = takenAt
        let snapshot = snapshots.take()
        // Stopping kills the queries, so this snapshot would wrongly show OmniSpaceWM as unavailable.
        guard !isStopping() else { return }
        lastObservedWall = snapshot.finishedAt

        let evaluation = evaluator.evaluate(snapshot)
        if !evaluation.pending.isEmpty {
            followUpAt = takenAt
        } else if let suppression = AnomalyEvaluator.suppression(snapshot.conditions) {
            // OmniSpaceWM may send nothing when the suppression ends, and a fault that it hid would go unseen.
            followUpAt = clock.uptime() + suppression.recheckMs
        }
        let anomalies = evaluation.confirmed.map { anomaly in
            var record = Record(t: snapshot.finishedAt, kind: .anomaly)
            record.anomaly = anomaly
            record.firstSeen = evaluator.firstSeen(anomaly)
            return record
        }

        if let base = journaled, takenAt - lastFullAt < Self.fullIntervalMs {
            var record = Record(t: snapshot.finishedAt, kind: .diff)
            record.diff = DiffCodec.diff(from: base, to: snapshot)
            if let result = append([record] + anomalies), !result.foreignWrite, !result.rotated {
                journaled = snapshot
                return
            }
            // The file no longer continues from our base, so give readers a new one.
            appendFull(snapshot, takenAt: takenAt)
        } else {
            appendFull(snapshot, takenAt: takenAt, followedBy: anomalies)
        }
    }

    public func finish() {
        let now = clock.wall()
        append([gap(from: lastObservedWall ?? now, to: now, reason: "recorder_stopped")])
    }

    private func appendFull(_ snapshot: Snapshot, takenAt: Int64, followedBy others: [Record] = []) {
        var record = Record(t: snapshot.finishedAt, kind: .snapshot)
        record.snapshot = snapshot
        guard append([record] + others) != nil else { return }
        journaled = snapshot
        lastFullAt = takenAt
    }

    private func breakContinuity() {
        evaluator.reset()
        followUpAt = nil
        journaled = nil
    }

    private func startRecord() -> Record {
        var record = Record(t: clock.wall(), kind: .start)
        record.recorderVersion = OmniSpaceRec.version
        record.omniwmVersion = recordedFacts.version?.version
        record.protocolVersion = recordedFacts.version?.protocolVersion
        record.omniwmBundleId = recordedFacts.bundleId
        return record
    }

    private func gap(from: Int64, to: Int64, reason: String) -> Record {
        var record = Record(t: to, kind: .gap)
        (record.from, record.to, record.reason) = (min(from, to), to, reason)
        return record
    }

    /// A full disk or a held lock must not end recording. The next success starts from a full snapshot.
    @discardableResult private func append(_ records: [Record]) -> AppendResult? {
        do {
            let result = try journal.append(records)
            journalFailing = false
            if result.foreignWrite || result.rotated { journaled = nil }
            return result
        } catch {
            if !journalFailing { log("cannot write the journal; will keep trying") }
            journalFailing = true
            journaled = nil
            return nil
        }
    }
}
