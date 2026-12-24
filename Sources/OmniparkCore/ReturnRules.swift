import AppKit

/// Decides how parktest's cleanup treats one window.
public enum ReturnRules {
    public enum Step: Equatable, Sendable {
        case nothing
        /// Send it to its original position and size.
        case putBack
        /// Its original place is gone, so send it here instead.
        case place(CGRect)
    }

    /// Where the window is now, from the window server.
    public enum Whereabouts: Equatable, Sendable {
        /// macOS gave no window list, which says nothing about this window.
        case unknown
        case closed
        case at(CGRect)

        public init(id: UInt32, in list: [ServerWindow]?) {
            guard let list else { self = .unknown; return }
            self = list.first { $0.id == id }.map { .at($0.bounds) } ?? .closed
        }
    }

    /// `isUncertain`: a move timed out and may still happen, so the window needs a later instruction even if it looks right.
    /// `area` is the usable area of the display that takes windows without a place, or nil if no display is active.
    public static func step(original: CGRect, now: Whereabouts, isUncertain: Bool, index: Int, usable: [CGRect], parking: CGRect?,
                            area: CGRect?) -> Step {
        if now == .closed { return .nothing }
        // Without any display there is nothing better to aim for than the original place.
        if let area, !Reachability.isReachable(original, usable: usable, parking: parking) {
            if case let .at(frame) = now, !isUncertain, Reachability.isReachable(frame, usable: usable, parking: parking) { return .nothing }
            return .place(GatherRules.placement(size: original.size, index: index, area: area))
        }
        if case let .at(frame) = now, !isUncertain, Geometry.isClose(frame, original) { return .nothing }
        return .putBack
    }
}

/// Turns a request to quit, such as Log Out or the Dock's Quit, into a flag. AppKit would otherwise end the process at once.
///
/// It refuses the request, because AppKit's "later" answer blocks inside the event loop that the cleanup needs. So a log out or restart
/// that is requested during a test is cancelled, and has to be chosen again once the windows are back.
@MainActor
public final class QuitGuard: NSObject, NSApplicationDelegate {
    private let onRequest: @MainActor () -> Void
    public init(onRequest: @escaping @MainActor () -> Void) { self.onRequest = onRequest }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        onRequest()
        return .terminateCancel
    }
}
