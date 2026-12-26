import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import TestAppCore

public enum LockResult: Sendable { case taken, busy, failed }

/// Everything that a parking test reads and does. A window has its CoreGraphics number as its ID.
@MainActor
public protocol ParkingMac: AnyObject {
    // Before a test
    /// Kept until the program ends for any reason.
    func lock() -> LockResult
    var applications: [Application] { get }
    /// Those that run at this moment. `applications` can lack one that was opened later.
    var runningWindowManagers: [WindowManager] { get }
    /// The path of the rescue command, or nil if it cannot be found.
    var gatherWindows: String? { get }
    /// The private display classes and methods that this macOS lacks.
    var missingDisplayParts: [String] { get }
    /// Whether macOS can give the number of another program's window.
    var canNumberWindows: Bool { get }
    var isTrusted: Bool { get }
    var terminalName: String? { get }
    /// The process that owns the windows of the terminal.
    var terminalPid: Int32? { get }

    // The saved positions
    /// Written completely before it replaces the one that was read or saved last.
    func save(_ data: Data) -> SavedChange
    /// Whether exactly this is saved. Unlike `readSaved`, it does not change which file may be replaced or deleted.
    func isSaved(_ data: Data) -> Bool
    /// Nil if nothing is saved.
    func readSaved() throws(Unreadable) -> Data?
    /// Only the file that was read or saved last.
    func deleteSaved() -> SavedChange
    /// Only the file that was read or saved last. Also gives the path where it is now, which no file had before.
    func setSavedAside() -> (change: SavedChange, path: String)
    /// Every file that this or an earlier version set aside. Fails if macOS does not list them all.
    func setAsideFiles() throws(Unreadable) -> [SetAsideFile]
    var savedPath: String { get }
    var date: Date { get }
    /// Differs after each start of the Mac, and only then. Nil if macOS does not say.
    var macStart: String? { get }
    /// The number of this process.
    var pid: Int32 { get }
    /// In microseconds since 1970. Nil if there is no such process.
    func processStart(of pid: Int32) throws(NoAnswer) -> Int?

    /// Goes on while the Mac sleeps. For the length of a test, and for times in the report.
    var now: Duration { get }
    /// Stands still while the Mac sleeps. For every limit, so that sleep does not use it up.
    var awake: Duration { get }
    /// How often macOS announced sleep.
    var sleeps: Int { get }
    /// From the announcement until the Mac has woken. Also true while the Mac runs for a while
    /// with its screens off.
    var isAsleep: Bool { get }
    /// Whether the main display is off.
    var isScreenAsleep: Bool { get }
    /// After Ctrl-C and similar requests.
    var stopWasRequested: Bool { get }
    /// When somebody last clicked or pressed a key, in the time of `awake`. Nil if macOS does not say.
    /// Only the moment is read, never which key it was.
    var lastInput: Duration? { get }
    /// When macOS changed to another Space since the start, in the time of `awake`. Only for the log.
    var spaceChanges: [Duration] { get }
    func wait(_ duration: Duration)
    func say(_ text: String)
    /// Only for the log. See `LoggedParkingMac`.
    func note(_ note: RunNote)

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
    /// Fails if any of them does not answer.
    func windows(of application: Application) throws(NoAnswer) -> [AppWindow]
    /// Only this one, by its number, so that another window that does not answer is no obstacle. Nil if the
    /// application does not list it.
    func window(_ number: Int, of application: Application) throws(NoAnswer) -> AppWindow?
    /// Whether the application answers at all, although one of its windows does not.
    func answers(_ pid: Int32) -> Bool
    func listedWindows() -> [ListedWindow]?
    /// Where macOS shows the window. Nil if it has closed, while it is minimized, and if macOS does not say.
    func frame(of window: Int) -> CGRect?
    /// The number of the process that has the window now. Nil if macOS lists no such window.
    func owner(of window: Int) throws(NoAnswer) -> Int32?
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
    public func note(_ note: RunNote) {}

    /// Why this program may not start. The lock is kept until the program ends.
    func lockProblem() -> String? {
        switch lock() {
        case .taken: nil
        case .busy: "Another parktest is running. Wait until it has ended."
        case .failed: "The lock file that keeps two tests apart could not be opened."
        }
    }

    /// Nil if nothing is saved any more.
    func deletionProblem() -> String? {
        switch deleteSaved() {
        case .done: nil
        case .failed: .savedNotDeleted(savedPath)
        case .replaced: .savedReplaced(savedPath)
        }
    }

    /// Whether a window of this test may still be open, and so may be hidden.
    func mayBeOpen(_ saved: SavedWindows) -> Bool {
        // `reopens` starts its application twice, and only the first one is in the file.
        if saved.command == .reopens, applications.contains(where: { $0.bundleID == TestAppKind.reopener.bundleID }) { return true }
        return saved.windows.contains { window in
            do throws(NoAnswer) {
                guard try owner(of: window.number) == window.pid else { return false }
                return try processStart(of: window.pid) == window.processStart
            } catch {
                return true
            }
        }
    }

    /// Why the windows of other applications cannot be moved.
    var accessProblems: [String] {
        var problems: [String] = []
        if !canNumberWindows {
            problems.append("This version of macOS does not give the numbers of windows (_AXUIElementGetWindow).")
        }
        if !isTrusted {
            problems.append(
                "\(terminalName ?? "The application that runs this command") needs permission to "
                    + "control other applications. Allow it in System Settings > Privacy & Security > System & App "
                    + "Protection Override, then run the command again. Before macOS 27.3, the list is called Device "
                    + "Control and Data Access.")
        }
        return problems
    }

    func usableDisplays(_ displays: [ConnectedDisplay]) -> [Display] {
        displays.map {
            Display(
                vendor: $0.vendor, product: $0.product, isMain: $0.isMain, frame: $0.frame,
                usable: usableArea(of: $0.id) ?? $0.frame)
        }
    }

    /// Whether these displays show as much of a window at `place` as earlier ones did of `original`. The usable
    /// areas of then are not known. A display that is still there is taken to have had the same menu bar and
    /// Dock, and any other one to have had none, so that too much is never taken for shown.
    func isShown(
        _ place: CGRect, on now: [ConnectedDisplay], asMuchAs original: CGRect,
        on before: [(key: String, frame: CGRect)]
    ) -> Bool {
        let earlier = before.map { old in
            let same = now.first { $0.key == old.key && $0.frame.size == old.frame.size }
            let usable = same.flatMap { display in
                usableArea(of: display.id)?.following(display.frame, to: old.frame)
            }
            return Display(vendor: 0, product: 0, isMain: false, frame: old.frame, usable: usable ?? old.frame)
        }
        return usableDisplays(now).show(place, asMuchAs: original, on: earlier)
    }
}
