import CoreGraphics
import OmniSpaceParkSettings

/// One run of the command that is being checked.
public struct Run: Sendable {
    /// Standard output and standard error together.
    public var output: String
    public var status: Int32
    public var seconds: Double
    /// False if it was stopped at the time limit.
    public var ended: Bool
    /// False if more output could still have come.
    public var outputIsComplete: Bool

    public init(
        output: String, status: Int32, seconds: Double, ended: Bool = true, outputIsComplete: Bool = true
    ) {
        self.output = output
        self.status = status
        self.seconds = seconds
        self.ended = ended
        self.outputIsComplete = outputIsComplete
    }
}

public enum TestWindow: String, Sendable {
    case normal, minimized, hidden, fullscreen, frozen
}

/// What the rescue check needs from the Mac. Tests use one with invented windows.
@MainActor public protocol Desk {
    var windowManagers: [WindowManager] { get }
    /// Whether the terminal may control at least one other application.
    var isTrusted: Bool { get }
    var testApplicationIsRunning: Bool { get }
    var screens: [Screen] { get }
    /// Shows whether a display came, went or moved.
    var displayFrames: [CGRect] { get }
    var pointer: CGPoint { get }

    /// Nil if macOS gives no list.
    func windows() -> [Window]?
    /// False if a window that is not on screen is closed, minimized or in a hidden application, or belongs to an
    /// application without a Dock icon, whose helper windows can be anywhere.
    func isOpen(_ window: Window) -> Bool
    /// The numbers of the windows that an application itself reports, also while they are minimized or it is
    /// hidden. Not its tabs, helper windows and closed windows. Nil if it did not answer.
    func reportedWindows(of pid: Int32) -> Set<Int>?
    /// Opens a test window and returns its number once it is ready, or nil if that failed.
    func open(_ kind: TestWindow, at frame: CGRect, title: String) -> Int?
    func isStillFrozen(_ window: Int) -> Bool
    /// macOS can still list the windows for a moment.
    func close(_ windows: [Int])
    func closeAll()
    func gatherWindows(_ arguments: [String], limit: Duration) -> Run
    func wait(_ duration: Duration)
    /// Tells the owner something at once.
    func say(_ text: String)
}
