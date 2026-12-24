import CoreGraphics
import Foundation

public enum WindowServer {
    /// Ordinary-level windows of every application, on screen or not. nil if macOS gives no list. Titles are never read.
    public static func windows() -> [ServerWindow]? {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else {
            return nil
        }
        return list.compactMap { w in
            guard (w[kCGWindowLayer] as? Int) == 0, (w[kCGWindowAlpha] as? Double ?? 1) > 0, let id = w[kCGWindowNumber] as? UInt32,
                  let pid = w[kCGWindowOwnerPID] as? Int32, let dictionary = w[kCGWindowBounds] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary) else { return nil }
            return ServerWindow(id: id, pid: pid, owner: w[kCGWindowOwnerName] as? String ?? "Process \(pid)", bounds: bounds,
                                isOnScreen: w[kCGWindowIsOnscreen] as? Bool ?? false)
        }
    }

    public static func frame(of id: UInt32) -> CGRect? { windows()?.first { $0.id == id }?.bounds }
}
