import ApplicationServices
import Foundation

/// One window, through Accessibility. AX calls are safe from any thread, and each window is used by one thread at a time.
public final class AXWindow: @unchecked Sendable {
    let element: AXUIElement
    public let windowID: UInt32?
    public let frame: CGRect
    public let kind: WindowFacts.Kind
    public let isMinimized: Bool, isFullscreen: Bool

    init(_ element: AXUIElement) throws(AXFailure) {
        self.element = element
        frame = try AX.frame(element)
        let subrole = try AX.value(element, kAXSubroleAttribute) as? String
        if subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole {
            kind = .ordinary
        } else {
            kind = try AX.value(element, kAXCloseButtonAttribute) == nil ? .other : .closable
        }
        isMinimized = try AX.value(element, kAXMinimizedAttribute) as? Bool ?? false
        isFullscreen = try AX.value(element, "AXFullScreen") as? Bool ?? false
        windowID = AX.windowID(element)
    }

    public func currentFrame() throws(AXFailure) -> CGRect { try AX.frame(element) }
    public func setPosition(_ p: CGPoint) throws(AXFailure) { try AX.set(element, kAXPositionAttribute, p) }
    public func setSize(_ s: CGSize) throws(AXFailure) { try AX.set(element, kAXSizeAttribute, s) }

    /// Moves the window and reads it back until `accept` is true. Applications may clamp or delay a move, so it tries twice.
    public func place(_ target: CGRect, resize: Bool, accept: (CGRect) -> Bool) throws(AXFailure) -> Bool {
        for _ in 0..<2 {
            try setPosition(target.origin)
            if resize {
                try setSize(target.size)
                // Some applications limit the size to the display the window was on, or shift it when it is resized.
                try setPosition(target.origin)
            }
            for _ in 0..<6 {
                if accept(try currentFrame()) { return true }
                usleep(50_000)
            }
        }
        return false
    }
}

public enum AXFailure: Error, Equatable, Sendable {
    /// The application did not answer in time.
    case unresponsive
    case refused(Int32)
}

public enum AX {
    /// The longest wait for one answer.
    public static let timeout: Float = 1

    /// True if permission was already granted. Never shows the macOS prompt.
    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Setting it on the system-wide element applies it to every call this process makes.
    public static func setTimeout() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), timeout) }

    /// An application's windows, except those that disappear or cannot be read. Windows on other Spaces may be left out by macOS.
    public static func windows(pid: pid_t) throws(AXFailure) -> [AXWindow] {
        guard let list = try value(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        var result: [AXWindow] = []
        for element in list {
            do { result.append(try AXWindow(element)) } catch where error != .unresponsive { continue }
        }
        return result
    }

    static func frame(_ element: AXUIElement) throws(AXFailure) -> CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p = try value(element, kAXPositionAttribute), let s = try value(element, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
              AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else {
            throw .refused(AXError.noValue.rawValue)
        }
        return CGRect(origin: origin, size: size)
    }

    /// nil if the element has no such value.
    static func value(_ element: AXUIElement, _ name: String) throws(AXFailure) -> CFTypeRef? {
        var result: CFTypeRef?
        let started = ProcessInfo.processInfo.systemUptime
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &result)
        if error == .noValue || error == .attributeUnsupported { return nil }
        try check(error, started)
        return result
    }

    static func set(_ element: AXUIElement, _ name: String, _ point: CGPoint) throws(AXFailure) {
        var point = point
        try set(element, name, AXValueCreate(.cgPoint, &point))
    }

    static func set(_ element: AXUIElement, _ name: String, _ size: CGSize) throws(AXFailure) {
        var size = size
        try set(element, name, AXValueCreate(.cgSize, &size))
    }

    private static func set(_ element: AXUIElement, _ name: String, _ value: AXValue?) throws(AXFailure) {
        guard let value else { throw .refused(AXError.failure.rawValue) }
        let started = ProcessInfo.processInfo.systemUptime
        try check(AXUIElementSetAttributeValue(element, name as CFString, value), started)
    }

    /// "Cannot complete" means a timeout only if the time was used up. A process that has no Accessibility support fails at once.
    private static func check(_ error: AXError, _ started: Double) throws(AXFailure) {
        guard error != .success else { return }
        let waited = ProcessInfo.processInfo.systemUptime - started
        throw error == .cannotComplete && waited >= Double(timeout) * 0.8 ? .unresponsive : .refused(error.rawValue)
    }

    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> AXError

    /// A private function that window managers commonly use. Looked up by name, so that its absence is not a crash.
    private static let getWindow: GetWindow? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")
        .map { unsafeBitCast($0, to: GetWindow.self) }

    static func windowID(_ element: AXUIElement) -> UInt32? {
        var id: UInt32 = 0
        guard let getWindow, getWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }
}

/// Runs one job per item at the same time, and stops waiting at a deadline. Late jobs are abandoned.
public enum Parallel {
    private final class Box<R: Sendable>: @unchecked Sendable {
        let lock = NSLock()
        var results: [Int: R] = [:]
    }

    public static func run<T: Sendable, R: Sendable>(_ items: [T], seconds: Double, _ job: @escaping @Sendable (T) -> R) -> [R?] {
        run(groups: items.map { [$0] }, seconds: seconds, job) { _ in false }.map { $0[0] }
    }

    /// Runs the groups at the same time, and the items of each group in order. Each result counts as soon as it is there, so a slow
    /// item does not lose those before it. If `stop` is true for a result, the rest of that group is left out.
    public static func run<T: Sendable, R: Sendable>(groups: [[T]], seconds: Double, _ job: @escaping @Sendable (T) -> R,
                                                     stop: @escaping @Sendable (R) -> Bool) -> [[R?]] {
        let boxes = groups.map { _ in Box<R>() }, all = DispatchGroup()
        for (group, box) in zip(groups, boxes) {
            all.enter()
            // A thread each: a hung job must not use up a shared pool.
            Thread.detachNewThread {
                for (index, item) in group.enumerated() {
                    let result = job(item)
                    box.lock.withLock { box.results[index] = result }
                    if stop(result) { break }
                }
                all.leave()
            }
        }
        _ = all.wait(timeout: .now() + seconds)
        return zip(groups, boxes).map { group, box in box.lock.withLock { group.indices.map { box.results[$0] } } }
    }
}
