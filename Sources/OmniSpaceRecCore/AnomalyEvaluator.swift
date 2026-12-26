/// Judges one snapshot at a time. Pure: all time comes from the snapshots' `startedAt`.
public struct AnomalyEvaluator: Sendable {
    public static let confirmAfterMs: Int64 = 3_000
    public static let maxSnapshotGapMs: Int64 = 3_500
    public static let displaySettleMs: Int64 = 5_000
    public static let spaceSettleMs: Int64 = 2_000
    /// How soon to look again while suppressed by something that has no known end.
    static let missionControlRecheckMs: Int64 = 2_000
    static let awayRecheckMs: Int64 = 15_000
    /// An overlap must exceed this in both dimensions to count.
    public static let overlapTolerance = 2.0

    /// Identity of an occurrence. The display of a leaked window may change without starting a new one.
    private struct Key: Hashable {
        var kind: AnomalyKind
        var windowId: Int?
        var display: String?
        init(_ a: Anomaly) {
            (kind, windowId) = (a.kind, a.windowId)
            display = a.windowId == nil ? a.display : nil
        }
    }

    private struct Track: Sendable {
        var anomaly: Anomaly
        var firstSeen: Int64
        var isConfirmed = false
    }

    private var tracks: [Key: Track] = [:]
    private var lastEvaluated: Int64?

    public init() {}

    /// Confirmed anomalies that were still present in the last evaluated snapshot.
    public var active: [Anomaly] { sorted(tracks.values.filter(\.isConfirmed)) }

    /// When a pending or active anomaly was first seen, in Unix milliseconds.
    public func firstSeen(_ anomaly: Anomaly) -> Int64? { tracks[Key(anomaly)]?.firstSeen }

    public mutating func reset() {
        tracks = [:]
        lastEvaluated = nil
    }

    public mutating func evaluate(_ snapshot: Snapshot) -> Evaluation {
        if let reason = Self.suppression(snapshot.conditions)?.reason {
            clearPending()
            lastEvaluated = nil
            return Evaluation(status: .suppressed(reason))
        }

        // Snapshots from two processes can be journaled slightly out of order.
        var now = snapshot.startedAt
        if let last = lastEvaluated {
            if abs(now - last) > Self.maxSnapshotGapMs { clearPending() } else { now = max(now, last) }
        }

        if let reason = Self.inconclusiveReason(snapshot) {
            // Not an observation, so `lastEvaluated` stays and the gap limit still applies.
            return Evaluation(status: .inconclusive(reason), pending: pending)
        }
        lastEvaluated = now

        let (found, inconclusiveWindows) = Self.judge(snapshot)
        let previous = tracks
        tracks = [:]
        var confirmed: [Track] = []
        for anomaly in found {
            let key = Key(anomaly)
            var track = previous[key] ?? Track(anomaly: anomaly, firstSeen: now)
            if !track.isConfirmed, now - track.firstSeen >= Self.confirmAfterMs {
                track.isConfirmed = true
                confirmed.append(track)
            }
            tracks[key] = track
        }
        return Evaluation(status: .evaluated, pending: pending, confirmed: sorted(confirmed),
                          inconclusiveWindows: inconclusiveWindows)
    }

    private var pending: [Anomaly] { sorted(tracks.values.filter { !$0.isConfirmed }) }

    /// Confirmed anomalies survive: they end only when an evaluated snapshot no longer shows them.
    private mutating func clearPending() { tracks = tracks.filter { $0.value.isConfirmed } }

    private func sorted(_ tracks: [Track]) -> [Anomaly] {
        tracks.map(\.anomaly).sorted {
            ($0.windowId ?? -1, $0.kind.rawValue, $0.display ?? "") < ($1.windowId ?? -1, $1.kind.rawValue, $1.display ?? "")
        }
    }

    /// Why these conditions suppress evaluation, and after how long they are worth reading again.
    static func suppression(_ c: Conditions) -> (reason: String, recheckMs: Int64)? {
        if c.screenLocked == true { return ("screen_locked", awayRecheckMs) }
        if c.displaysAsleep == true { return ("displays_asleep", awayRecheckMs) }
        if c.missionControl == true { return ("mission_control", missionControlRecheckMs) }
        if let ms = c.msSinceDisplayChange, ms < displaySettleMs { return ("display_change", displaySettleMs - ms) }
        if let ms = c.msSinceSpaceChange, ms < spaceSettleMs { return ("space_change", spaceSettleMs - ms) }
        return nil
    }

    private static func inconclusiveReason(_ s: Snapshot) -> String? {
        for source in ["displays", "windows", "workspaces", "coreGraphics"] where s.unavailable.contains(source) {
            return "unavailable_\(source)"
        }
        return s.displays.isEmpty ? "no_displays" : nil
    }

    private static func judge(_ s: Snapshot) -> (found: [Anomaly], inconclusive: Int) {
        var found = s.displays.filter { ($0.activeWorkspace ?? "").isEmpty }
            .map { Anomaly(kind: .uncoveredDisplay, display: $0.id) }
        var inconclusive = 0
        for window in s.windows {
            switch judge(window, in: s) {
            case .normal: break
            case .inconclusive: inconclusive += 1
            case let .anomaly(kind, display):
                found.append(Anomaly(kind: kind, windowId: window.windowId, bundleId: window.bundleId,
                                     workspace: window.workspace, display: display))
            }
        }
        return (found, inconclusive)
    }

    private enum Verdict {
        case normal, inconclusive
        /// `display` is where a leaked or misplaced window is seen, otherwise its workspace's display.
        case anomaly(AnomalyKind, display: String?)
    }

    private static func judge(_ w: WindowState, in s: Snapshot) -> Verdict {
        if w.isHosted || w.isAppHidden || w.layoutReason == "native-fullscreen" { return .normal }
        let workspace = s.workspaces.first { $0.rawName == w.workspace || $0.id == w.workspace }
        let home = w.display ?? workspace?.display

        switch w.hiddenReason {
        case "workspace-inactive", "scratchpad":
            return judgeHidden(w, in: s)
        case "tab-inactive", "layout-transient":
            return .normal
        case .some:
            return .inconclusive
        case nil:
            break
        }

        guard w.isVisible else {
            // OmniSpaceWM gives a reason only for windows that it hid. One that it failed to hide has none.
            if let workspace, !workspace.isVisible { return judgeHidden(w, in: s) }
            // Minimized, on another macOS Space, or lost: OmniSpaceWM's query does not say which.
            return .inconclusive
        }
        guard let cg = w.cg else { return .anomaly(.missing, display: home) }
        let frame = cg.frame
        // Too small to exceed the overlap tolerance anywhere.
        guard frame.width > overlapTolerance, frame.height > overlapTolerance else { return .inconclusive }
        guard s.displays.contains(where: { touches(frame, $0.frame) }) else { return .anomaly(.stranded, display: home) }

        if w.mode == "floating" { return .normal }
        // A window on an inactive macOS Space can be ordered in without being on screen.
        guard w.mode == "tiling", cg.isOnscreen, let homeDisplay = s.displays.first(where: { $0.id == home })
        else { return .inconclusive }
        let half = frame.width * frame.height / 2
        guard area(frame, homeDisplay.frame) <= half else { return .normal }
        let other = s.displays.first { $0.id != homeDisplay.id && area(frame, $0.frame) > half }
        return other.map { .anomaly(.wrongDisplay, display: $0.id) } ?? .normal
    }

    /// For a window that should not be on screen.
    private static func judgeHidden(_ w: WindowState, in s: Snapshot) -> Verdict {
        guard let cg = w.cg else { return .inconclusive }
        guard cg.isOnscreen else { return .normal }
        let seen = s.displays.filter { touches(cg.frame, $0.visibleFrame) }
            .max { area(cg.frame, $0.visibleFrame) < area(cg.frame, $1.visibleFrame) }
        return seen.map { .anomaly(.leaked, display: $0.id) } ?? .normal
    }

    private static func touches(_ a: Rect, _ b: Rect) -> Bool {
        let o = Geometry.overlap(a, b)
        return o.width > overlapTolerance && o.height > overlapTolerance
    }

    private static func area(_ a: Rect, _ b: Rect) -> Double {
        let o = Geometry.overlap(a, b)
        return o.width * o.height
    }
}
