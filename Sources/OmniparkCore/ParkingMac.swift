import CoreGraphics
import TestAppCore

public enum LockResult: Sendable { case taken, busy, failed }

/// Everything that a parking test reads and does. A window has its CoreGraphics number as its ID.
@MainActor
public protocol ParkingMac: AnyObject {
    // Before a test
    /// Kept until the program ends for any reason.
    func lock() -> LockResult
    var applications: [Application] { get }
    /// The path of the rescue command, or nil if it cannot be found.
    var gatherWindows: String? { get }
    /// The private display classes and methods that this macOS lacks.
    var missingDisplayParts: [String] { get }
    /// Whether macOS can give the number of another program's window.
    var canNumberWindows: Bool { get }
    var isTrusted: Bool { get }
    var terminalName: String? { get }

    var now: Duration { get }
    /// After Ctrl-C and similar requests.
    var stopWasRequested: Bool { get }
    func wait(_ duration: Duration)
    func say(_ text: String)

    /// Every state of the displays since the last call, oldest first. The last one is from now.
    func readings() -> [DisplayReading]
    /// The area without the menu bar and the Dock.
    func usableArea(of display: UInt32) -> CGRect?
    /// Works once. Nil if macOS refuses.
    func createParkingDisplay() -> UInt32?
    /// Changes every position in one step, and only for as long as this program runs.
    /// macOS can choose another place, so the result must be read back.
    func setOrigins(_ origins: [UInt32: CGPoint]) -> Bool
    func removeParkingDisplay()

    /// Gives the number of each window, in the same order.
    func openOwnWindows(at frames: [CGRect]) -> [Int]
    func closeOwnWindows()
    func windows(of application: Application) throws(NoAnswer) -> [AppWindow]
    func listedWindows() -> [ListedWindow]?
    /// Where macOS shows the window. Nil if it has closed.
    func frame(of window: Int) -> CGRect?
    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer)
    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer)

    // One test application at a time
    /// Whether it was built.
    func hasTestApp(_ kind: TestAppKind) -> Bool
    /// Starts the program itself, so that it closes when this program ends for any reason.
    func startTestApp(_ kind: TestAppKind, _ arguments: [String]) -> Bool
    /// The one that was started last.
    var testApp: TestAppStatus? { get }
    /// The same as choosing Quit. It does not wait.
    func quitTestApp()
    /// Works on a frozen one too. It does not wait.
    func killTestApp()
    /// Deletes what Test Reopener saved, and nothing else. False if it is still there.
    func forgetSavedPosition() -> Bool
}

extension ParkingMac {
    func usableDisplays(_ displays: [ConnectedDisplay]) -> [Display] {
        displays.map {
            Display(
                vendor: $0.vendor, product: $0.product, isMain: $0.isMain, frame: $0.frame,
                usable: usableArea(of: $0.id) ?? $0.frame)
        }
    }
}
