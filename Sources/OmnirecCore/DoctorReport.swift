import Foundation

public struct DoctorReport: Codable, Equatable, Sendable {
    /// One bundle ID, display and kind.
    public struct Group: Codable, Equatable, Sendable {
        public var kind: AnomalyKind
        public var bundleId: String?
        public var display: String?
        public var displayName: String?
        public var occurrences: Int
        public var firstSeen: Int64
        public var lastSeen: Int64
    }

    public struct Occurrence: Codable, Equatable, Sendable {
        public var anomaly: Anomaly
        public var firstSeen: Int64
        public var lastSeen: Int64
        /// True when only the recorder's own anomaly record shows it, because its snapshots could not be replayed.
        public var recordedOnly: Bool
    }

    public struct Gap: Codable, Equatable, Sendable {
        public var from: Int64
        public var to: Int64
        public var reason: String
    }

    /// The 60 seconds before a marker, plus up to 2 seconds after it so that its own snapshot is included.
    public struct Marker: Codable, Equatable, Sendable {
        public var t: Int64
        public var source: String?
        public var snapshotAvailable: Bool?
        public var missing: [String]
        public var evaluatedSnapshots: Int
        public var suppressedSnapshots: Int
        public var inconclusiveSnapshots: Int
        public var windowChanges: Int
        public var workspaceSwitches: Int
        public var displayChanges: Int
        public var anomalies: [Occurrence]
        /// Seen, but not for three seconds.
        public var unconfirmed: [Anomaly]
        public var gaps: [Gap]
    }

    public var schema = 1
    public var from: Int64
    public var to: Int64
    public var firstRecord: Int64?
    public var lastRecord: Int64?
    /// Every kind is present, including those with a count of zero.
    public var counts: [String: Int]
    public var groups: [Group]
    public var occurrences: [Occurrence]
    public var markers: [Marker]
    public var gaps: [Gap]
    public var gapMs: Int64
    public var evaluatedMs: Int64
    public var suppressedMs: [String: Int64]
    public var inconclusiveMs: [String: Int64]
    public var evaluatedSnapshots: Int
    public var suppressedSnapshots: Int
    public var inconclusiveSnapshots: Int
    /// Window observations, not distinct windows, that could not be judged.
    public var inconclusiveWindows: Int
    /// Snapshots judged although a session condition could not be determined.
    public var unknownConditionSnapshots: Int
    /// Counted over both files, whatever the reported period.
    public var skippedLines: Int
    public var unusableDiffs: Int
    public var notes: [String]
    /// 0 no anomalies, 1 anomalies, 2 insufficient data.
    public var exitStatus: Int32

    public func text() -> String {
        var out: [String] = []
        let verdict = switch exitStatus {
        case 0: "no anomalies"
        case 1: "anomalies found"
        default: "insufficient data"
        }
        out.append("omnirec doctor: \(verdict)")
        out.append("Period: \(Self.time(from)) to \(Self.time(to))")
        if let firstRecord, let lastRecord {
            out.append("Records: \(Self.time(firstRecord)) to \(Self.time(lastRecord))")
        } else {
            out.append("Records: none in this period")
        }

        out.append("\nAnomalies")
        for kind in AnomalyKind.allCases { out.append("  \(kind.rawValue): \(counts[kind.rawValue] ?? 0)") }
        for g in groups {
            out.append("  - \(g.kind.rawValue), \(Self.clean(g.bundleId ?? "no application")), "
                + "display \(display(g.display)), \(g.occurrences)x, "
                + "first \(Self.time(g.firstSeen)), last \(Self.time(g.lastSeen))")
        }

        out.append("\nCoverage")
        out.append("  Snapshots: \(evaluatedSnapshots) evaluated, \(suppressedSnapshots) suppressed, \(inconclusiveSnapshots) inconclusive")
        out.append("  Evaluated time: \(Self.duration(evaluatedMs))")
        out.append("  Suppressed time: \(Self.durations(suppressedMs))")
        out.append("  Inconclusive time: \(Self.durations(inconclusiveMs))")
        out.append("  Inconclusive window observations: \(inconclusiveWindows)")
        out.append("  Snapshots with unknown session conditions: \(unknownConditionSnapshots)")
        out.append("  Skipped lines: \(skippedLines); unusable diffs: \(unusableDiffs)")
        out.append("  Recording gaps: \(gaps.count), \(Self.duration(gapMs)) in total")
        out += gaps.map { "  - " + Self.line($0) }

        out.append("\nMarkers: \(markers.count)")
        for m in markers {
            out.append("  \(Self.time(m.t)), source \(Self.clean(m.source ?? "none")), "
                + "snapshot \(m.snapshotAvailable.map { $0 ? "available" : "not available" } ?? "unknown")"
                + (m.missing.isEmpty ? "" : ", missing \(Self.clean(m.missing.joined(separator: ", ")))"))
            out.append("    60 seconds before: \(m.evaluatedSnapshots) evaluated, \(m.suppressedSnapshots) suppressed, "
                + "\(m.inconclusiveSnapshots) inconclusive; \(m.windowChanges) window changes, "
                + "\(m.workspaceSwitches) workspace switches, \(m.displayChanges) display changes")
            out += m.anomalies.map { "    - \(describe($0.anomaly)), \(Self.time($0.firstSeen)) to \(Self.time($0.lastSeen))" }
            out += m.unconfirmed.map { "    - \(describe($0)), seen for less than 3 seconds" }
            out += m.gaps.map { "    - gap: " + Self.line($0) }
        }

        out.append("\nNotes")
        out += notes.map { "  - \($0)" }
        return out.joined(separator: "\n") + "\n"
    }

    private func describe(_ a: Anomaly) -> String {
        a.kind.rawValue + (a.windowId.map { " window \($0)" } ?? "") + (a.bundleId.map { " " + Self.clean($0) } ?? "")
            + " on display \(display(a.display))"
    }

    private func display(_ id: String?) -> String {
        guard let id else { return "unknown" }
        let name = groups.first { $0.display == id }?.displayName
        return Self.clean(name.map { "\($0) (\(id))" } ?? id)
    }

    private static func line(_ g: Gap) -> String {
        "\(time(g.from)) to \(time(g.to)) (\(duration(g.to - g.from))): \(clean(g.reason))"
    }

    /// Journal strings must not be able to control the terminal.
    private static func clean(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter {
            $0.properties.generalCategory != .control && $0.properties.generalCategory != .format
        }))
    }

    private static func time(_ ms: Int64) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: .current))
    }

    private static func duration(_ ms: Int64) -> String {
        let s = ms / 1000
        if s >= 3600 { return "\(s / 3600)h \(s % 3600 / 60)m \(s % 60)s" }
        return s >= 60 ? "\(s / 60)m \(s % 60)s" : "\(Double(ms / 100) / 10)s"
    }

    private static func durations(_ values: [String: Int64]) -> String {
        let total = duration(values.values.reduce(0, +))
        let parts = values.sorted { $0.key < $1.key }.map { "\($0.key) \(duration($0.value))" }
        return parts.isEmpty ? total : "\(total) (\(parts.joined(separator: ", ")))"
    }
}
