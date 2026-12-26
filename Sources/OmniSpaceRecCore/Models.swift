import Foundation

/// All frames in these models use OmniSpaceWM's space: points, bottom-left origin on the main display, y up.
/// Core Graphics bounds are converted exactly once, by `Geometry.fromCoreGraphics`.
public struct Rect: Codable, Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        (self.x, self.y, self.width, self.height) = (x, y, width, height)
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public struct DisplayState: Codable, Equatable, Sendable {
    public var id: String
    public var uuid: String?
    public var name: String?
    public var isMain: Bool
    public var frame: Rect
    public var visibleFrame: Rect
    /// `rawName` of the active workspace, never its display name (which is user text).
    public var activeWorkspace: String?
    public init(id: String, uuid: String? = nil, name: String? = nil, isMain: Bool, frame: Rect, visibleFrame: Rect, activeWorkspace: String? = nil) {
        (self.id, self.uuid, self.name, self.isMain) = (id, uuid, name, isMain)
        (self.frame, self.visibleFrame, self.activeWorkspace) = (frame, visibleFrame, activeWorkspace)
    }
}

public struct WorkspaceState: Codable, Equatable, Sendable {
    public var id: String
    public var rawName: String
    public var layout: String?
    public var display: String?
    public var isVisible: Bool
    public init(id: String, rawName: String, layout: String? = nil, display: String? = nil, isVisible: Bool) {
        (self.id, self.rawName, self.layout, self.display, self.isVisible) = (id, rawName, layout, display, isVisible)
    }
}

/// What Core Graphics reports for one window. Never add the window name here.
public struct CGWindowState: Codable, Equatable, Sendable {
    public var frame: Rect
    public var layer: Int
    public var isOnscreen: Bool
    public var alpha: Double
    public init(frame: Rect, layer: Int, isOnscreen: Bool, alpha: Double) {
        (self.frame, self.layer, self.isOnscreen, self.alpha) = (frame, layer, isOnscreen, alpha)
    }
}

public struct WindowState: Codable, Equatable, Sendable {
    public var windowId: Int
    public var pid: Int32
    /// Bundle ID only. OmniSpaceWM's `app.name` can be a window title, so it is never stored.
    public var bundleId: String?
    /// True for windows OmniSpaceWM draws itself; they are never judged.
    public var isHosted: Bool
    public var workspace: String?
    public var display: String?
    public var frame: Rect?
    public var mode: String?
    public var layoutReason: String?
    public var isVisible: Bool
    public var isAppHidden: Bool
    public var hiddenReason: String?
    public var columnIndex: Int?
    /// nil when Core Graphics does not list the window. Meaningful only if `Snapshot.unavailable` lacks "coreGraphics".
    public var cg: CGWindowState?
    public init(windowId: Int, pid: Int32, bundleId: String? = nil, isHosted: Bool = false, workspace: String? = nil, display: String? = nil,
                frame: Rect? = nil, mode: String? = nil, layoutReason: String? = nil, isVisible: Bool, isAppHidden: Bool = false,
                hiddenReason: String? = nil, columnIndex: Int? = nil, cg: CGWindowState? = nil) {
        (self.windowId, self.pid, self.bundleId, self.isHosted) = (windowId, pid, bundleId, isHosted)
        (self.workspace, self.display, self.frame, self.mode) = (workspace, display, frame, mode)
        (self.layoutReason, self.isVisible, self.isAppHidden) = (layoutReason, isVisible, isAppHidden)
        (self.hiddenReason, self.columnIndex, self.cg) = (hiddenReason, columnIndex, cg)
    }
}

/// Session facts that suppress evaluation. nil means "could not be determined".
public struct Conditions: Codable, Equatable, Sendable {
    public var screenLocked: Bool?
    public var displaysAsleep: Bool?
    public var missionControl: Bool?
    public var msSinceDisplayChange: Int64?
    public var msSinceSpaceChange: Int64?
    public init(screenLocked: Bool? = nil, displaysAsleep: Bool? = nil, missionControl: Bool? = nil, msSinceDisplayChange: Int64? = nil, msSinceSpaceChange: Int64? = nil) {
        (self.screenLocked, self.displaysAsleep, self.missionControl) = (screenLocked, displaysAsleep, missionControl)
        (self.msSinceDisplayChange, self.msSinceSpaceChange) = (msSinceDisplayChange, msSinceSpaceChange)
    }
}

public struct Snapshot: Codable, Equatable, Sendable {
    /// Unix milliseconds when collection began and ended. The queries are separate, so a snapshot is not atomic.
    public var startedAt: Int64
    public var finishedAt: Int64
    public var windows: [WindowState]
    public var displays: [DisplayState]
    public var workspaces: [WorkspaceState]
    public var conditions: Conditions
    /// Sources that failed: any of "windows", "displays", "workspaces", "coreGraphics".
    public var unavailable: [String]
    public init(startedAt: Int64, finishedAt: Int64, windows: [WindowState], displays: [DisplayState], workspaces: [WorkspaceState],
                conditions: Conditions = .init(), unavailable: [String] = []) {
        (self.startedAt, self.finishedAt, self.windows, self.displays) = (startedAt, finishedAt, windows, displays)
        (self.workspaces, self.conditions, self.unavailable) = (workspaces, conditions, unavailable)
    }
}

public enum AnomalyKind: String, Codable, CaseIterable, Sendable {
    case leaked, stranded, missing
    case wrongDisplay = "wrong_display"
    case uncoveredDisplay = "uncovered_display"
}

public struct Anomaly: Codable, Equatable, Hashable, Sendable {
    public var kind: AnomalyKind
    public var windowId: Int?
    public var bundleId: String?
    public var workspace: String?
    public var display: String?
    public init(kind: AnomalyKind, windowId: Int? = nil, bundleId: String? = nil, workspace: String? = nil, display: String? = nil) {
        (self.kind, self.windowId, self.bundleId, self.workspace, self.display) = (kind, windowId, bundleId, workspace, display)
    }
}

/// Result of feeding one snapshot to `AnomalyEvaluator`.
public struct Evaluation: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case evaluated
        case suppressed(String)
        case inconclusive(String)
    }
    public var status: Status
    /// Seen, but not yet for three seconds. Non-empty means: take a follow-up snapshot in about one second.
    public var pending: [Anomaly]
    /// Crossed the three-second threshold on this snapshot. Reported once per occurrence.
    public var confirmed: [Anomaly]
    /// Windows skipped because their state could not be judged.
    public var inconclusiveWindows: Int
    public init(status: Status, pending: [Anomaly] = [], confirmed: [Anomaly] = [], inconclusiveWindows: Int = 0) {
        (self.status, self.pending, self.confirmed, self.inconclusiveWindows) = (status, pending, confirmed, inconclusiveWindows)
    }
}

/// Changes since the previous snapshot or diff record. An empty diff is a heartbeat: "observed, nothing changed".
public struct SnapshotDiff: Codable, Equatable, Sendable {
    /// `startedAt` of the state this diff applies to. Replay skips a diff whose base is not the current state.
    public var base: Int64?
    public var startedAt: Int64
    public var finishedAt: Int64
    public var changedWindows: [WindowState]?
    public var removedWindows: [Int]?
    public var displays: [DisplayState]?
    public var workspaces: [WorkspaceState]?
    public var conditions: Conditions
    public var unavailable: [String]
}

/// One line of the journal. Encoded flat: `schema`, `t`, `kind`, then only the fields that kind uses.
public struct Record: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case start, snapshot, diff, mark, anomaly, gap }
    /// Version of the recording format. Raise it when a field or a fixed code changes its name or meaning.
    public static let currentSchema = 2
    public var schema = Record.currentSchema
    public var t: Int64
    public var kind: Kind
    /// start: recorder and OmniSpaceWM build facts.
    public var recorderVersion: String?
    public var appVersion: String?
    public var appBundleId: String?
    public var protocolVersion: Int?
    /// snapshot
    public var snapshot: Snapshot?
    /// diff
    public var diff: SnapshotDiff?
    /// mark
    public var source: String?
    public var snapshotAvailable: Bool?
    public var missing: [String]?
    /// anomaly
    public var anomaly: Anomaly?
    public var firstSeen: Int64?
    /// gap: from/to in Unix milliseconds and a fixed reason code, never free text from OmniSpaceWM.
    public var from: Int64?
    public var to: Int64?
    public var reason: String?
    public init(t: Int64, kind: Kind) { (self.t, self.kind) = (t, kind) }
}
