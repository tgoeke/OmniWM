import Foundation
@testable import OmniSpaceRecCore

/// All data built here is synthetic. Coordinates of the home layout are estimates from the spec.
enum Synthetic {
    static let main = display("1", Rect(x: 0, y: 0, width: 3360, height: 1890), top: 30, active: "1", isMain: true)
    static let upper = display("2", Rect(x: 0, y: 1890, width: 3360, height: 1890), top: 30, active: "6")
    static let left = display("3", Rect(x: -2160, y: -60, width: 2160, height: 3840), top: 24, active: "8")
    static let right = display("4", Rect(x: 3360, y: 400, width: 1692, height: 3008), top: 30, active: "9")
    static let home = [main, upper, left, right]
    static let workspaces = [("1", "1", true), ("2", "1", false), ("6", "2", true), ("8", "3", true), ("9", "4", true)]
        .map { WorkspaceState(id: "ws-\($0.0)", rawName: $0.0, display: $0.1, isVisible: $0.2) }
    static let clear = Conditions(screenLocked: false, displaysAsleep: false, missionControl: false)

    static func display(_ id: String, _ f: Rect, top: Double = 0, bottom: Double = 0, left: Double = 0, right: Double = 0,
                        active: String?, isMain: Bool = false) -> DisplayState {
        DisplayState(id: id, name: "Synthetic \(id)", isMain: isMain, frame: f,
                     visibleFrame: Rect(x: f.x + left, y: f.y + bottom, width: f.width - left - right, height: f.height - top - bottom),
                     activeWorkspace: active)
    }

    static func window(_ id: Int = 1, _ frame: Rect = Rect(x: 10, y: 10, width: 800, height: 600), workspace: String = "1",
                       display: String? = "1", hidden: String? = nil, visible: Bool? = nil, mode: String? = "tiling",
                       onscreen: Bool = true) -> WindowState {
        WindowState(windowId: id, pid: 100, bundleId: "example.synthetic.app", workspace: workspace, display: display, frame: frame,
                    mode: mode, layoutReason: "standard", isVisible: visible ?? (hidden == nil), hiddenReason: hidden,
                    cg: CGWindowState(frame: frame, layer: 0, isOnscreen: onscreen, alpha: 1))
    }

    static func snapshot(_ t: Int64 = 0, _ windows: [WindowState] = [], displays: [DisplayState] = home,
                         conditions: Conditions = clear, unavailable: [String] = []) -> Snapshot {
        Snapshot(startedAt: t, finishedAt: t + 20, windows: windows, displays: displays, workspaces: workspaces,
                 conditions: conditions, unavailable: unavailable)
    }

    static func record(_ s: Snapshot) -> Record {
        var r = Record(t: s.finishedAt, kind: .snapshot)
        r.snapshot = s
        return r
    }

    static func diff(_ from: Snapshot, _ to: Snapshot) -> Record {
        var r = Record(t: to.finishedAt, kind: .diff)
        r.diff = DiffCodec.diff(from: from, to: to)
        return r
    }

    static func mark(_ t: Int64, source: String = "synthetic") -> Record {
        var r = Record(t: t, kind: .mark)
        (r.source, r.snapshotAvailable) = (source, true)
        return r
    }

    static func gap(_ from: Int64, _ to: Int64) -> Record {
        var r = Record(t: to, kind: .gap)
        (r.from, r.to, r.reason) = (from, to, "synthetic_gap")
        return r
    }

    static func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Bundle.module.resourceURL!.appendingPathComponent("Fixtures/Doctor/\(name)"))
    }
}

/// A folder that is removed when the value goes away.
final class TemporaryFolder: Sendable {
    let root: URL
    var journal: URL { root.appendingPathComponent("logs") }
    var current: URL { journal.appendingPathComponent("journal.jsonl") }
    var previous: URL { journal.appendingPathComponent("journal.1.jsonl") }
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("osrec-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: root) }
}
