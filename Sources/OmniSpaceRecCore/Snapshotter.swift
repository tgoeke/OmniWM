import AppKit
import Foundation
import Synchronization

public protocol SnapshotTaking: Sendable {
    func take() -> Snapshot
}

/// Queries OmniSpaceWM and Core Graphics at the same time and joins the results by window number.
public struct Snapshotter: SnapshotTaking {
    let locator: any OmniSpaceLocating
    let client: OmniSpaceClient
    let windowServer: any WindowServerReading
    let conditions: any ConditionsReading
    let now: @Sendable () -> Int64
    /// When OmniSpaceWM's window list is missing, record what Core Graphics sees instead. Used for marks only.
    let recordsUnmanagedWindows: Bool
    let bundleId: @Sendable (Int32) -> String?

    public init(locator: any OmniSpaceLocating, client: OmniSpaceClient, windowServer: any WindowServerReading, conditions: any ConditionsReading,
                now: @escaping @Sendable () -> Int64 = SystemClock.wallMs, recordsUnmanagedWindows: Bool = false,
                bundleId: @escaping @Sendable (Int32) -> String? = { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }) {
        (self.locator, self.client, self.windowServer, self.conditions) = (locator, client, windowServer, conditions)
        (self.now, self.recordsUnmanagedWindows, self.bundleId) = (now, recordsUnmanagedWindows, bundleId)
    }

    private struct Answers {
        var windows: [WindowState]?
        var displays: [DisplayState]?
        var workspaces: [WorkspaceState]?
    }
    private final class Box: Sendable { let answers = Mutex(Answers()) }

    public func take() -> Snapshot {
        let startedAt = now()
        let box = Box()
        let group = DispatchGroup()
        if let location = locator.locate() {
            let queue = DispatchQueue.global(qos: .userInitiated)
            queue.async(group: group) { [client] in
                let result = try? client.windows(location).get()
                box.answers.withLock { $0.windows = result }
            }
            queue.async(group: group) { [client] in
                let result = try? client.displays(location).get()
                box.answers.withLock { $0.displays = result }
            }
            queue.async(group: group) { [client] in
                let result = try? client.workspaces(location).get()
                box.answers.withLock { $0.workspaces = result }
            }
        }
        let capture = windowServer.capture()
        group.wait() // Bounded: every query has its own timeout.
        let answers = box.answers.withLock { $0 }

        var windows = answers.windows ?? []
        if let capture {
            for index in windows.indices { windows[index].cg = capture.windows[windows[index].windowId]?.state }
            if answers.windows == nil, recordsUnmanagedWindows {
                windows = capture.windows.filter { $0.value.state.layer == 0 }.sorted { $0.key < $1.key }.compactMap {
                    // Without an owner, for example one that has just quit, it could be a window of the original OmniWM.
                    guard let bundleId = bundleId($0.value.pid) else { return nil }
                    return WindowState(windowId: $0.key, pid: $0.value.pid, bundleId: bundleId, isVisible: false, cg: $0.value.state)
                }
            }
        }
        windows.removeAll { $0.bundleId.map(RunningAppLocator.originalBundleIds.contains) ?? false }
        var unavailable: [String] = []
        if answers.windows == nil { unavailable.append("windows") }
        if answers.displays == nil { unavailable.append("displays") }
        if answers.workspaces == nil { unavailable.append("workspaces") }
        if capture == nil { unavailable.append("coreGraphics") }
        let conditions = conditions.read(missionControl: capture?.missionControl)
        return Snapshot(startedAt: startedAt, finishedAt: max(startedAt, now()), windows: windows, displays: answers.displays ?? [],
                        workspaces: answers.workspaces ?? [], conditions: conditions, unavailable: unavailable)
    }
}
