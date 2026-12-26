import Foundation

public enum DoctorError: Error, Equatable, CustomStringConvertible {
    case invalidHours
    public var description: String { "hours must be greater than 0 and at most \(Int(Doctor.maxHours))" }
}

public enum Doctor {
    static let maxHours = 87_600.0

    /// Replays the journal and reports on the last `hours` before `now` (Unix milliseconds).
    public static func report(directory: URL, hours: Double, now: Int64) throws -> DoctorReport {
        guard hours > 0, hours <= maxHours else { throw DoctorError.invalidHours }
        var replay = Replay(from: now - Int64(hours * 3_600_000), to: now)
        let skipped = try JournalReader.forEach(in: directory) { replay.consume($0) }
        return replay.finish(skipped)
    }
}

/// Replays everything, so that state at the start of the period is right, but counts only what falls inside it.
private struct Replay {
    /// The recorder writes at least every 60 seconds. A longer silence was not observed.
    static let maxSilenceMs: Int64 = 90_000
    static let markerBeforeMs: Int64 = 60_000
    static let markerAfterMs: Int64 = 2_000

    struct Observation {
        var t: Int64
        var status: Evaluation.Status
        var pending: [Anomaly]
        var windowChanges = 0
        var workspaceSwitches = 0
        var displayChanged = false
    }

    let from: Int64, to: Int64

    var evaluator = AnomalyEvaluator()
    var state: Snapshot?
    var cursor: (t: Int64, status: Evaluation.Status?)?

    var open: [DoctorReport.Occurrence] = []
    var closed: [DoctorReport.Occurrence] = []
    var recorded: [DoctorReport.Occurrence] = []
    var observations: [Observation] = []
    var marks: [Record] = []
    var gaps: [DoctorReport.Gap] = []
    var displayNames: [String: String] = [:]
    var spans: [(from: Int64, to: Int64, status: Evaluation.Status)] = []
    var lostDiffAt: Int64?
    var inconclusiveWindows = 0, unknownConditions = 0, unusableDiffs = 0
    var firstRecord: Int64?, lastRecord: Int64?

    init(from: Int64, to: Int64) { (self.from, self.to) = (from, to) }

    func inPeriod(_ t: Int64) -> Bool { from <= t && t <= to }

    mutating func consume(_ r: Record) {
        if inPeriod(r.t) {
            firstRecord = min(firstRecord ?? r.t, r.t)
            lastRecord = max(lastRecord ?? r.t, r.t)
        }
        switch r.kind {
        case .start:
            // After a gap record, a restart soon afterwards leaves nothing else to report.
            if let cursor, cursor.status != nil || r.t - cursor.t > AnomalyEvaluator.maxSnapshotGapMs {
                addGap(cursor.t, r.t, "recorder_restarted")
            }
            interrupt(at: r.t)
        case .gap:
            guard let start = r.from, let end = r.to else { return }
            advance(to: start)
            addGap(start, end, r.reason ?? "unspecified")
            interrupt(at: end)
        case .snapshot:
            guard let snapshot = r.snapshot else { return }
            // After another process writes, the recorder repeats its last state in full. Nothing was lost or newly seen.
            if snapshot.startedAt == lostDiffAt { unusableDiffs -= 1 }
            lostDiffAt = nil
            if snapshot.startedAt == state?.startedAt, snapshot.finishedAt == state?.finishedAt { state = snapshot } else { observe(snapshot) }
        case .diff:
            guard let diff = r.diff else { return }
            guard let state, diff.base == state.startedAt else {
                if inPeriod(r.t) { (unusableDiffs, lostDiffAt) = (unusableDiffs + 1, diff.startedAt) }
                return
            }
            observe(DiffCodec.apply(diff, to: state))
        case .mark:
            if inPeriod(r.t) { marks.append(r) }
        case .anomaly:
            if let anomaly = r.anomaly {
                recorded.append(.init(anomaly: anomaly, firstSeen: min(r.firstSeen ?? r.t, r.t), lastSeen: r.t, recordedOnly: true))
            }
        }
    }

    private mutating func observe(_ s: Snapshot) {
        let previous = state
        state = s
        for display in s.displays { if let name = display.name { displayNames[display.id] = name } }

        let result = evaluator.evaluate(s)
        advance(to: s.startedAt)
        cursor = (max(cursor?.t ?? s.startedAt, s.startedAt), result.status)

        if result.status == .evaluated {
            for anomaly in result.confirmed {
                open.append(.init(anomaly: anomaly, firstSeen: evaluator.firstSeen(anomaly) ?? s.startedAt,
                                  lastSeen: s.startedAt, recordedOnly: false))
            }
            let active = Set(evaluator.active)
            closed += open.filter { !active.contains($0.anomaly) }
            open.removeAll { !active.contains($0.anomaly) }
            for i in open.indices { open[i].lastSeen = max(open[i].lastSeen, s.startedAt) }
        }

        guard inPeriod(s.startedAt) else { return }
        inconclusiveWindows += result.inconclusiveWindows
        if result.status == .evaluated,
           s.conditions.screenLocked == nil || s.conditions.displaysAsleep == nil || s.conditions.missionControl == nil {
            unknownConditions += 1
        }
        var observation = Observation(t: s.startedAt, status: result.status, pending: result.pending)
        // A failed source reads as empty, which is not a change.
        if let previous, previous.unavailable.isEmpty, s.unavailable.isEmpty {
            let diff = DiffCodec.diff(from: previous, to: s)
            observation.windowChanges = (diff.changedWindows?.count ?? 0) + (diff.removedWindows?.count ?? 0)
            let before = Dictionary(previous.displays.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
            observation.workspaceSwitches = s.displays.count { d in
                before[d.id].map { $0.activeWorkspace != d.activeWorkspace } ?? false
            }
            observation.displayChanged = previous.displays.count != s.displays.count
                || s.displays.contains { before[$0.id]?.frame != $0.frame }
        }
        observations.append(observation)
    }

    /// Attributes the time since the last observation to what that observation found.
    private mutating func advance(to t: Int64) {
        guard let cursor, t > cursor.t else { return }
        guard t - cursor.t <= Self.maxSilenceMs else { return addGap(cursor.t, t, "no_records") }
        let start = max(cursor.t, from), end = min(t, to)
        if let status = cursor.status, start < end { spans.append((start, end, status)) }
    }

    private mutating func addGap(_ start: Int64, _ end: Int64, _ reason: String) {
        let gap = DoctorReport.Gap(from: max(start, from), to: min(end, to), reason: reason)
        if gap.from < gap.to { gaps.append(gap) }
    }

    /// Nothing was observed up to `t`, so nothing seen before it continues.
    private mutating func interrupt(at t: Int64) {
        evaluator.reset()
        closed += open
        open = []
        cursor = (max(cursor?.t ?? t, t), nil)
    }

    mutating func finish(_ skipped: SkippedLines) -> DoctorReport {
        advance(to: to)
        let replayed = closed + open
        let unmatched = recorded.filter { r in !replayed.contains { Self.sameOccurrence($0, r) } }
        let occurrences = (replayed + unmatched)
            .filter { $0.lastSeen >= from && $0.firstSeen <= to }
            .sorted { ($0.firstSeen, $0.anomaly.windowId ?? -1) < ($1.firstSeen, $1.anomaly.windowId ?? -1) }

        var counts = Dictionary(uniqueKeysWithValues: AnomalyKind.allCases.map { ($0.rawValue, 0) })
        for o in occurrences { counts[o.anomaly.kind.rawValue, default: 0] += 1 }

        let evaluated = observations.count { $0.status == .evaluated }
        let suppressed = observations.count { if case .suppressed = $0.status { true } else { false } }
        let sortedGaps = gaps.sorted { ($0.from, $0.to) < ($1.from, $1.to) }
        let unobserved = Self.union(sortedGaps)

        // The recorder keeps taking snapshots while OmniSpaceWM is unreachable. That time belongs to the gap alone.
        var evaluatedMs: Int64 = 0, suppressedMs: [String: Int64] = [:], inconclusiveMs: [String: Int64] = [:]
        for span in spans {
            let ms = span.to - span.from - unobserved.reduce(0) { $0 + max(0, min($1.upperBound, span.to) - max($1.lowerBound, span.from)) }
            guard ms > 0 else { continue }
            switch span.status {
            case .evaluated: evaluatedMs += ms
            case let .suppressed(reason): suppressedMs[reason, default: 0] += ms
            case let .inconclusive(reason): inconclusiveMs[reason, default: 0] += ms
            }
        }

        return DoctorReport(
            from: from, to: to, firstRecord: firstRecord, lastRecord: lastRecord,
            counts: counts, groups: groups(occurrences), occurrences: occurrences,
            markers: marks.map { marker($0, occurrences, sortedGaps) },
            gaps: sortedGaps, gapMs: unobserved.reduce(0) { $0 + $1.upperBound - $1.lowerBound },
            evaluatedMs: evaluatedMs, suppressedMs: suppressedMs, inconclusiveMs: inconclusiveMs,
            evaluatedSnapshots: evaluated, suppressedSnapshots: suppressed,
            inconclusiveSnapshots: observations.count - evaluated - suppressed,
            inconclusiveWindows: inconclusiveWindows, unknownConditionSnapshots: unknownConditions,
            skippedLines: skipped.total, unusableDiffs: unusableDiffs,
            notes: notes(occurrences, skipped),
            exitStatus: !occurrences.isEmpty ? 1 : evaluated == 0 ? 2 : 0
        )
    }

    private func notes(_ occurrences: [DoctorReport.Occurrence], _ skipped: SkippedLines) -> [String] {
        var notes = ["misplaced is not checked: osctl reports the live window position, not the intended one, "
            + "so there is nothing to compare it with."]
        let recordedOnly = occurrences.count(where: \.recordedOnly)
        if recordedOnly > 0 {
            notes.append("\(recordedOnly) of the anomalies come only from the recorder's own records, because their snapshots could not be replayed.")
        }
        if skipped.otherFormat > 0 {
            notes.append("\(skipped.otherFormat) of the skipped lines are in another version of the recording format, which this osrec cannot read.")
        }
        if let firstRecord, firstRecord - from > Self.maxSilenceMs {
            notes.append("The records start later than the period. Nothing is known about the time before them.")
        }
        return notes
    }

    private func groups(_ occurrences: [DoctorReport.Occurrence]) -> [DoctorReport.Group] {
        struct Key: Hashable { var kind: AnomalyKind, bundleId: String?, display: String? }
        return Dictionary(grouping: occurrences) {
            Key(kind: $0.anomaly.kind, bundleId: $0.anomaly.bundleId, display: $0.anomaly.display)
        }.map { key, members in
            DoctorReport.Group(
                kind: key.kind, bundleId: key.bundleId, display: key.display,
                displayName: key.display.flatMap { displayNames[$0] }, occurrences: members.count,
                firstSeen: members.map(\.firstSeen).min() ?? 0, lastSeen: members.map(\.lastSeen).max() ?? 0
            )
        }.sorted {
            ($0.kind.rawValue, $0.firstSeen, $0.bundleId ?? "", $0.display ?? "")
                < ($1.kind.rawValue, $1.firstSeen, $1.bundleId ?? "", $1.display ?? "")
        }
    }

    private func marker(_ mark: Record, _ occurrences: [DoctorReport.Occurrence], _ gaps: [DoctorReport.Gap]) -> DoctorReport.Marker {
        let period = (mark.t - Self.markerBeforeMs) ... (mark.t + Self.markerAfterMs)
        let seen = observations.filter { period.contains($0.t) }
        let anomalies = occurrences.filter { $0.lastSeen >= period.lowerBound && $0.firstSeen <= period.upperBound }
        var unconfirmed: [Anomaly] = []
        for anomaly in seen.flatMap(\.pending)
        where !unconfirmed.contains(anomaly) && !anomalies.contains(where: { Self.sameSubject($0.anomaly, anomaly) }) {
            unconfirmed.append(anomaly)
        }
        let evaluated = seen.count { $0.status == .evaluated }
        let suppressed = seen.count { if case .suppressed = $0.status { true } else { false } }
        return DoctorReport.Marker(
            t: mark.t, source: mark.source, snapshotAvailable: mark.snapshotAvailable, missing: mark.missing ?? [],
            evaluatedSnapshots: evaluated, suppressedSnapshots: suppressed,
            inconclusiveSnapshots: seen.count - evaluated - suppressed,
            windowChanges: seen.reduce(0) { $0 + $1.windowChanges },
            workspaceSwitches: seen.reduce(0) { $0 + $1.workspaceSwitches },
            displayChanges: seen.count(where: \.displayChanged),
            anomalies: anomalies, unconfirmed: unconfirmed,
            gaps: gaps.filter { $0.to >= period.lowerBound && $0.from <= mark.t }
        )
    }

    private static func sameSubject(_ a: Anomaly, _ b: Anomaly) -> Bool {
        a.kind == b.kind && a.windowId == b.windowId && (a.windowId != nil || a.display == b.display)
    }

    private static func sameOccurrence(_ a: DoctorReport.Occurrence, _ b: DoctorReport.Occurrence) -> Bool {
        let slack = AnomalyEvaluator.maxSnapshotGapMs
        return sameSubject(a.anomaly, b.anomaly) && a.firstSeen <= b.lastSeen + slack && b.firstSeen <= a.lastSeen + slack
    }

    /// Gaps can overlap: a restarted recorder may report one that its absence already implies.
    private static func union(_ sorted: [DoctorReport.Gap]) -> [Range<Int64>] {
        sorted.reduce(into: []) { merged, gap in
            if let last = merged.last, gap.from <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound ..< max(last.upperBound, gap.to)
            } else {
                merged.append(gap.from ..< gap.to)
            }
        }
    }
}
