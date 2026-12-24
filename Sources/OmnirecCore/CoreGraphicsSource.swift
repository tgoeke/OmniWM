import AppKit
import CoreGraphics
import Foundation

public struct WindowServerCapture: Sendable {
    public struct Window: Sendable {
        public var pid: Int32
        public var state: CGWindowState
    }
    public var windows: [Int: Window]
    /// Mission Control, App Exposé or Show Desktop is on screen.
    public var missionControl: Bool
    public init(windows: [Int: Window], missionControl: Bool) { (self.windows, self.missionControl) = (windows, missionControl) }
}

public protocol WindowServerReading: Sendable {
    /// nil when the window list cannot be read, for example without a login session.
    func capture() -> WindowServerCapture?
}

public struct CoreGraphicsSource: WindowServerReading {
    public init() {}

    public func capture() -> WindowServerCapture? {
        let main = CGDisplayBounds(CGMainDisplayID())
        guard main.height > 0,
              let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[CFString: Any]], !list.isEmpty
        else { return nil }
        return Self.parse(list, displays: OnlineDisplays.bounds() ?? [main], mainDisplayHeight: main.height) {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        }
    }

    /// Never reads `kCGWindowName`. The owner name is only compared, and only for system overlays.
    static func parse(_ list: [[CFString: Any]], displays: [CGRect], mainDisplayHeight: Double, bundleId: (Int32) -> String?) -> WindowServerCapture {
        var capture = WindowServerCapture(windows: [:], missionControl: false)
        for entry in list {
            guard let id = entry[kCGWindowNumber] as? Int, let pid = entry[kCGWindowOwnerPID] as? Int32,
                  let dictionary = entry[kCGWindowBounds] as? NSDictionary, let bounds = CGRect(dictionaryRepresentation: dictionary),
                  [bounds.origin.x, bounds.origin.y, bounds.width, bounds.height].allSatisfy(\.isFinite)
            else { continue }
            let layer = entry[kCGWindowLayer] as? Int ?? 0
            let onscreen = entry[kCGWindowIsOnscreen] as? Bool ?? false
            let alpha = entry[kCGWindowAlpha] as? Double ?? 1
            capture.windows[id] = .init(pid: pid, state: CGWindowState(
                frame: Geometry.fromCoreGraphics(bounds, mainDisplayHeight: mainDisplayHeight), layer: layer, isOnscreen: onscreen,
                alpha: alpha.isFinite ? alpha : 1))
            if !capture.missionControl, onscreen, layer == 18 || layer == 19, displays.contains(where: { covers(bounds, $0) }) {
                capture.missionControl = isOverlay(layer: layer, bundleId: bundleId(pid), ownerName: entry[kCGWindowOwnerName] as? String)
            }
        }
        return capture
    }

    /// Through macOS 26 the Dock draws Exposé at layer 18. From macOS 27 WindowManager draws Mission Control and App
    /// Exposé at layer 19 and Show Desktop at layer 18. Only display-sized surfaces count, because Stage Manager also
    /// draws small ones at layer 19. The owner name is a fallback for when the process has no bundle ID.
    private static func isOverlay(layer: Int, bundleId: String?, ownerName: String?) -> Bool {
        let windowManager = bundleId.map { $0 == "com.apple.WindowManager" } ?? (ownerName == "WindowManager")
        let dock = bundleId.map { $0 == "com.apple.dock" } ?? (ownerName == "Dock")
        return windowManager || (layer == 18 && dock)
    }

    private static func covers(_ window: CGRect, _ display: CGRect) -> Bool {
        !display.isEmpty && window.insetBy(dx: -1, dy: -1).contains(display)
    }
}

enum OnlineDisplays {
    static func ids() -> [CGDirectDisplayID]? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return Array(ids.prefix(Int(count)))
    }

    static func bounds() -> [CGRect]? { ids()?.map(CGDisplayBounds) }
}
