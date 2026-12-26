import Foundation

public struct Status: Equatable, Sendable {
    /// An observation older than this means that recording has stalled: the recorder writes at least every 60 seconds.
    static let staleAfterMs: Int64 = 180_000

    public var recorderPid: Int32?
    public var agent: LaunchAgent.State
    public var app: Result<OmniSpaceVersion, OmniSpaceFailure>
    public var journalPath: String
    /// Ages in milliseconds.
    public var lastRecordAge: Int64?
    public var lastObservationAge: Int64?
    /// Sources missing from the latest observation.
    public var lastMissing: [String]
    public var lastGapReason: String?
    public var skippedLines: Int
    /// Of the skipped lines, those in another version of the recording format.
    public var otherFormatLines = 0
    public var journalError: Bool

    public static func collect(directory: URL, agent: LaunchAgent, locator: any OmniSpaceLocating, client: OmniSpaceClient, now: Int64) -> Status {
        let app = locator.locate().map(client.version) ?? .failure(.notRunning)
        var status = Status(recorderPid: RecorderLock.holder(directory: directory), agent: agent.state, app: app,
                            journalPath: directory.appendingPathComponent(Journal.currentName).path, lastMissing: [], skippedLines: 0, journalError: false)
        do {
            let skipped = try JournalReader.forEach(in: directory) { record in
                status.lastRecordAge = max(0, now - record.t)
                switch record.kind {
                case .snapshot, .diff:
                    status.lastObservationAge = max(0, now - record.t)
                    status.lastMissing = record.snapshot?.unavailable ?? record.diff?.unavailable ?? []
                case .gap: status.lastGapReason = record.reason
                case .start, .mark, .anomaly: break
                }
            }
            (status.skippedLines, status.otherFormatLines) = (skipped.total, skipped.otherFormat)
        } catch { status.journalError = true }
        return status
    }

    public var isHealthy: Bool {
        guard recorderPid != nil, case .success = app, !journalError, lastMissing.isEmpty, let lastObservationAge else { return false }
        return lastObservationAge <= Self.staleAfterMs
    }

    public var text: String {
        var lines: [String] = []
        lines.append("Recorder:         " + (recorderPid.map { $0 > 0 ? "running (pid \($0))" : "running" } ?? "not running"))
        lines.append("LaunchAgent:      " + agent.rawValue)
        switch app {
        case .success(let version):
            lines.append("OmniSpaceWM IPC:  working, version \(version.version ?? "unknown"), protocol \(version.protocolVersion.map(String.init) ?? "unknown")")
        case .failure(let reason): lines.append("OmniSpaceWM IPC:  unavailable (\(reason.rawValue))")
        }
        lines.append("Journal:          " + journalPath + (journalError ? " (cannot be read)" : ""))
        lines.append("Last record:      " + Self.age(lastRecordAge))
        lines.append("Last observation: " + Self.age(lastObservationAge) + (lastMissing.isEmpty ? "" : ", without " + lastMissing.joined(separator: ", ")))
        if let lastGapReason { lines.append("Last gap:         " + lastGapReason) }
        if skippedLines > 0 { lines.append("Unreadable lines: \(skippedLines)" + (otherFormatLines > 0 ? ", \(otherFormatLines) of them in another version of the recording format" : "")) }
        return lines.joined(separator: "\n")
    }

    private static func age(_ ms: Int64?) -> String {
        guard let ms else { return "none" }
        let seconds = ms / 1000
        return switch seconds {
        case ..<120: "\(seconds) s ago"
        case ..<7200: "\(seconds / 60) min ago"
        default: "\(seconds / 3600) h ago"
        }
    }
}
