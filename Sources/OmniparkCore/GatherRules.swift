import CoreGraphics

/// What gather-windows knows about one window that Accessibility can see.
public struct WindowFacts: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A normal window or dialog.
        case ordinary
        /// Something else with a close button. Rescued if stranded, but `--all` leaves it alone.
        case closable
        /// No close button: a borderless window, or an overlay or helper. Rescued if stranded and large enough to be a real window.
        case other
    }

    public var windowID: UInt32?
    public var pid: Int32
    public var app: String
    public var frame: CGRect
    public var kind: Kind
    public var isMinimized: Bool
    public var isFullscreen: Bool
    public var isAppHidden: Bool
    /// False for overlays: transparent windows and those above the ordinary level.
    public var isOrdinaryLevel: Bool

    public init(windowID: UInt32?, pid: Int32, app: String, frame: CGRect, kind: Kind = .ordinary, isMinimized: Bool = false,
                isFullscreen: Bool = false, isAppHidden: Bool = false, isOrdinaryLevel: Bool = true) {
        (self.windowID, self.pid, self.app, self.frame, self.kind) = (windowID, pid, app, frame, kind)
        (self.isMinimized, self.isFullscreen, self.isAppHidden) = (isMinimized, isFullscreen, isAppHidden)
        self.isOrdinaryLevel = isOrdinaryLevel
    }
}

/// One entry of the window server's list. It has no title, on purpose.
public struct ServerWindow: Equatable, Sendable {
    public var id: UInt32
    public var pid: Int32
    public var owner: String
    public var bounds: CGRect
    public var isOnScreen: Bool

    public init(id: UInt32, pid: Int32, owner: String, bounds: CGRect, isOnScreen: Bool) {
        (self.id, self.pid, self.owner, self.bounds, self.isOnScreen) = (id, pid, owner, bounds, isOnScreen)
    }
}

public enum GatherRules {
    public enum Skip: String, CaseIterable, Sendable {
        case minimized = "minimized", hidden = "in hidden applications", fullscreen
    }

    public enum Action: Equatable, Sendable { case move, leave, skip(Skip) }

    /// Smaller windows without a close button are the helpers that most applications keep off screen.
    static func isLargeEnough(_ frame: CGRect) -> Bool { frame.width >= 100 && frame.height >= 100 }

    public static func action(for w: WindowFacts, usable: [CGRect], parking: CGRect?, all: Bool) -> Action {
        let isReachable = Reachability.isReachable(w.frame, usable: usable, parking: parking)
        if w.kind == .other, isReachable || !w.isOrdinaryLevel || !isLargeEnough(w.frame) { return .leave }
        if w.isAppHidden { return .skip(.hidden) }
        if w.isMinimized { return .skip(.minimized) }
        if w.isFullscreen { return .skip(.fullscreen) }
        if !isReachable { return .move }
        return all && w.kind == .ordinary ? .move : .leave
    }

    /// Stranded windows that Accessibility did not list. They may be on another Space, or belong to an unresponsive application.
    ///
    /// Applications in `regular` have a Dock icon. Others, such as menu bar applications, only count if they are in `unanswered`:
    /// one that did answer has listed its windows, and the rest are its helpers.
    public static func unlisted(server: [ServerWindow], listed: [WindowFacts], regular: Set<Int32>, unanswered: Set<Int32>,
                                ignoringPIDs: Set<Int32>, usable: [CGRect], parking: CGRect?) -> [ServerWindow] {
        let ids = Set(listed.compactMap(\.windowID))
        return server.filter { w in
            guard regular.contains(w.pid) || unanswered.contains(w.pid), !ids.contains(w.id), !ignoringPIDs.contains(w.pid),
                  isLargeEnough(w.bounds), !Reachability.isReachable(w.bounds, usable: usable, parking: parking) else { return false }
            // The unselected tabs of a tabbed window are separate windows with the same frame.
            return w.isOnScreen || !listed.contains { $0.pid == w.pid && Geometry.isClose($0.frame, w.bounds) }
        }
    }

    /// Fits the window in `area`, shrinking it only if it is too large, and offsets each window from the one before.
    public static func placement(size: CGSize, index: Int, area: CGRect) -> CGRect {
        let width = min(size.width, area.width), height = min(size.height, area.height)
        func offset(_ room: CGFloat) -> CGFloat { room >= 1 ? CGFloat((index + 1) * 28 % (Int(room) + 1)) : 0 }
        return CGRect(x: area.minX + offset(area.width - width), y: area.minY + offset(area.height - height), width: width, height: height)
    }

    /// The main display's index, or the largest other display when the main one is virtual, the parking display or not listed.
    /// A virtual display is used only if there is no other.
    public static func destination(physical: [CGRect], virtual: Set<Int> = []) -> Int? {
        let real = physical.indices.filter { !virtual.contains($0) }
        let candidates = real.isEmpty ? Array(physical.indices) : real
        return candidates.first { physical[$0].origin == .zero }
            ?? candidates.max { physical[$0].width * physical[$0].height < physical[$1].width * physical[$1].height }
    }
}

public struct GatherReport: Sendable {
    public var isDryRun = false
    public var moved: [String] = []
    public var failed: [String] = []
    /// Owners of stranded windows that Accessibility did not list, for applications that did answer.
    public var unseen: [String] = []
    public var unresponsive: [String] = []
    /// Applications that were answering, but had too many or too slow windows for the time limit.
    public var outOfTime: [String] = []
    /// Owners of stranded windows that belong to unresponsive applications.
    public var blocked: [String] = []
    public var skipped: [GatherRules.Skip: Int] = [:]
    /// Of `moved`, how many were out of reach. A dry run leaves these where they are.
    public var strandedCount = 0

    public init() {}

    public enum Attempt: Equatable, Sendable { case arrived, notArrived, unresponsive }

    /// One window that gather-windows tried to move.
    public struct Move: Sendable {
        public var app: String
        /// It was out of reach before.
        public var isStranded: Bool
        /// nil if time ran out first, or an earlier window showed that the application is not responding.
        public var attempt: Attempt?
        /// Where the window server says it is now. It has the last word. nil if it does not know.
        public var frame: CGRect?
        public init(app: String, isStranded: Bool, attempt: Attempt?, frame: CGRect?) {
            (self.app, self.isStranded, self.attempt, self.frame) = (app, isStranded, attempt, frame)
        }
    }

    /// Adds the results for one application. `area` is the usable area that its windows were sent to.
    public mutating func record(_ moves: [Move], area: CGRect, usable: [CGRect], parking: CGRect?) {
        guard let app = moves.first?.app else { return }
        if moves.contains(where: { $0.attempt == .unresponsive }) { unresponsive.append(app) }
        else if moves.contains(where: { $0.attempt == nil }) { outOfTime.append(app) }
        for move in moves {
            // Any reachable place rescues a stranded window. The others were in reach already, so they must be on the main display.
            let goal = move.isStranded ? usable : [area]
            let isThere = move.frame.map { Reachability.isReachable($0, usable: goal, parking: parking) } ?? (move.attempt == .arrived)
            if isThere { moved.append(move.app) } else { failed.append(move.app) }
        }
    }

    /// Adds the stranded windows that Accessibility did not list.
    public mutating func record(unlisted: [ServerWindow], unresponsive pids: Set<Int32>) {
        for window in unlisted {
            if pids.contains(window.pid) { blocked.append(window.owner) } else { unseen.append(window.owner) }
        }
    }

    public var exitStatus: Int32 {
        failed.isEmpty && unseen.isEmpty && blocked.isEmpty && !(isDryRun && strandedCount > 0) ? 0 : 1
    }

    public var lines: [String] {
        var lines: [String] = []
        let verb = isDryRun ? "Would move" : "Moved"
        lines.append(moved.isEmpty ? "\(verb) no windows." : "\(verb) \(Self.count(moved.count)): \(Self.tally(moved)).")
        if !failed.isEmpty { lines.append("Could not move \(Self.count(failed.count)): \(Self.tally(failed)).") }
        if !unresponsive.isEmpty { lines.append("Not responding, so not checked fully: \(Self.tally(unresponsive, counts: false)).") }
        if !outOfTime.isEmpty {
            lines.append("Ran out of time for: \(Self.tally(outOfTime, counts: false)). Run gather-windows again to finish.")
        }
        if !blocked.isEmpty { lines.append("Still out of reach in those applications: \(Self.tally(blocked)).") }
        if !unseen.isEmpty {
            lines.append("Possibly still out of reach: \(Self.tally(unseen)). Accessibility cannot see these windows. They may be on "
                + "another Space (desktop). Switch to each Space and run gather-windows again.")
        }
        let skips = GatherRules.Skip.allCases.compactMap { kind in skipped[kind].map { "\($0) \(kind.rawValue)" } }
        if !skips.isEmpty { lines.append("Left alone: \(skips.joined(separator: ", ")).") }
        if exitStatus == 0, unresponsive.isEmpty {
            lines.append("Every window that macOS reported is within reach. Windows on other Spaces may not be reported.")
        }
        return lines
    }

    static func count(_ n: Int) -> String { n == 1 ? "1 window" : "\(n) windows" }

    static func tally(_ apps: [String], counts: Bool = true) -> String {
        Dictionary(grouping: apps, by: { $0 }).sorted { $0.key < $1.key }
            .map { counts ? "\($0.key) (\($0.value.count))" : $0.key }.joined(separator: ", ")
    }
}
