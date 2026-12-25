import CoreGraphics

/// A window in the macOS window list. Its title is never read.
public struct Window: Codable, Equatable, Sendable {
    public var number: Int
    public var pid: Int32
    public var application: String
    /// Belongs to one of the four test applications.
    public var isTest: Bool
    public var isOnScreen: Bool
    public var alpha: Double
    public var frame: CGRect
    /// Set by `markingMenuBars`.
    var isMenuBar = false

    public init(
        number: Int, pid: Int32, application: String, isTest: Bool, isOnScreen: Bool, alpha: Double = 1,
        frame: CGRect
    ) {
        self.number = number
        self.pid = pid
        self.application = application
        self.isTest = isTest
        self.isOnScreen = isOnScreen
        self.alpha = alpha
        self.frame = frame
    }

    /// Tells it from every other window, without its title.
    var label: String { "\(application), window \(number) of process \(pid)" }

    /// Leaves out invisible helpers.
    var canBeSeen: Bool { alpha >= 0.1 && !frame.isEmpty }

    /// Also leaves out small helpers, which come and go while someone works.
    var looksReal: Bool { canBeSeen && frame.width >= 100 && frame.height >= 50 }

    /// macOS keeps one for each application on each display, and moves them when the displays change.
    /// The one in view is on a higher layer, so a window in view is never one.
    fileprivate func looksLikeMenuBar(on displays: [CGRect]) -> Bool {
        !isOnScreen && frame.height < 50 && displays.contains { $0.origin == frame.origin && $0.width == frame.width }
    }
}

extension [Window] {
    /// Marked and not left out, because a toolbar that is hidden at this moment can look the same.
    public func markingMenuBars(on displays: [CGRect]) -> [Window] {
        map {
            var window = $0
            window.isMenuBar = window.looksLikeMenuBar(on: displays)
            return window
        }
    }
}
