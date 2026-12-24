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

    /// Leaves out menu bars, invisible helpers and other things that are not really windows.
    var looksReal: Bool { alpha >= 0.1 && frame.width >= 100 && frame.height >= 50 }
}
