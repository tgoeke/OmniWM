import AppKit
import CoreGraphics
import Foundation
import Synchronization

public protocol ConditionsReading: Sendable {
    /// `missionControl` comes from the window list that was read for the same snapshot.
    func read(missionControl: Bool?) -> Conditions
}

/// Session facts at one moment, plus when the displays and the active Space last changed.
public final class SessionConditions: ConditionsReading {
    public struct Probes: Sendable {
        var locked: @Sendable () -> Bool?
        var asleep: @Sendable () -> Bool?
        /// Changes whenever a display is added, removed, moved or resized.
        var arrangement: @Sendable () -> [CGRect]?

        public static let live = Probes(
            locked: {
                guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
                // Another user's session on the console also hides this one's windows.
                let onConsole = session[kCGSessionOnConsoleKey as String] as? Bool ?? true
                return !onConsole || session["CGSSessionScreenIsLocked"] as? Bool ?? false
            },
            asleep: { OnlineDisplays.ids()?.allSatisfy { CGDisplayIsAsleep($0) != 0 } },
            arrangement: { OnlineDisplays.bounds() })
    }

    private struct History {
        var displayChange: Int64
        var spaceChange: Int64
        var arrangement: [CGRect]?
    }

    private let probes: Probes
    private let uptime: @Sendable () -> Int64
    /// nil for a one-off reading, which cannot know about earlier changes.
    private let history: Mutex<History?>
    private let onChange: @Sendable () -> Void

    /// With `tracksChanges`, the times count from creation until a change is seen. That is a lower bound, so it can only
    /// suppress evaluation for longer, never less.
    ///
    /// `onChange` is called on any thread when a display or Space changed, or the user came back. OmniSpaceWM may send no event then.
    public init(tracksChanges: Bool, probes: Probes = .live, uptime: @escaping @Sendable () -> Int64 = SystemClock.uptimeMs,
                onChange: @escaping @Sendable () -> Void = {}) {
        (self.probes, self.uptime, self.onChange) = (probes, uptime, onChange)
        let now = uptime()
        history = Mutex(tracksChanges ? History(displayChange: now, spaceChange: now, arrangement: probes.arrangement()) : nil)
    }

    public func noteDisplayChange() {
        let now = uptime()
        history.withLock { $0?.displayChange = now }
        onChange()
    }

    public func noteSpaceChange() {
        let now = uptime()
        history.withLock { $0?.spaceChange = now }
        onChange()
    }

    public func read(missionControl: Bool?) -> Conditions {
        let arrangement = probes.arrangement()
        let now = uptime()
        let times: (Int64, Int64)? = history.withLock {
            guard var current = $0 else { return nil }
            // Backs up the reconfiguration callback, in case one is missed.
            if let arrangement, arrangement != current.arrangement {
                current.displayChange = now
                current.arrangement = arrangement
                $0 = current
            }
            return (max(0, now - current.displayChange), max(0, now - current.spaceChange))
        }
        return Conditions(screenLocked: probes.locked(), displaysAsleep: probes.asleep(), missionControl: missionControl,
                          msSinceDisplayChange: times?.0, msSinceSpaceChange: times?.1)
    }

    /// Starts listening for changes. Needs a running main run loop, and `self` must live until the process ends.
    public func observe() {
        CGDisplayRegisterReconfigurationCallback({ _, _, context in
            guard let context else { return }
            Unmanaged<SessionConditions>.fromOpaque(context).takeUnretainedValue().noteDisplayChange()
        }, Unmanaged.passRetained(self).toOpaque())
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: nil) { [self] _ in noteSpaceChange() }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: nil) { [self] _ in onChange() }
        }
        // Undocumented. Without it, the recorder's slow re-check notices the unlock.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: nil) { [self] _ in onChange() }
    }
}
