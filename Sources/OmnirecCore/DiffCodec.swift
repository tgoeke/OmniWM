public enum DiffCodec {
    public static func diff(from: Snapshot, to: Snapshot) -> SnapshotDiff {
        let old = byID(from.windows), new = byID(to.windows)
        let changed = new.values.filter { old[$0.windowId] != $0 }.sorted { $0.windowId < $1.windowId }
        let removed = old.keys.filter { new[$0] == nil }.sorted()
        return SnapshotDiff(
            base: from.startedAt,
            startedAt: to.startedAt,
            finishedAt: to.finishedAt,
            changedWindows: changed.isEmpty ? nil : changed,
            removedWindows: removed.isEmpty ? nil : removed,
            displays: from.displays == to.displays ? nil : to.displays,
            workspaces: from.workspaces == to.workspaces ? nil : to.workspaces,
            conditions: to.conditions,
            unavailable: to.unavailable
        )
    }

    /// Window order carries no meaning, so the result is sorted by window ID.
    public static func apply(_ d: SnapshotDiff, to: Snapshot) -> Snapshot {
        var windows = byID(to.windows)
        for id in d.removedWindows ?? [] { windows[id] = nil }
        for window in d.changedWindows ?? [] { windows[window.windowId] = window }
        return Snapshot(
            startedAt: d.startedAt,
            finishedAt: d.finishedAt,
            windows: windows.values.sorted { $0.windowId < $1.windowId },
            displays: d.displays ?? to.displays,
            workspaces: d.workspaces ?? to.workspaces,
            conditions: d.conditions,
            unavailable: d.unavailable
        )
    }

    private static func byID(_ windows: [WindowState]) -> [Int: WindowState] {
        Dictionary(windows.map { ($0.windowId, $0) }, uniquingKeysWith: { $1 })
    }
}
