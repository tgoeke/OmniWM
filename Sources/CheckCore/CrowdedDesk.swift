import CoreGraphics

/// One run of `parktest`, which is never ended by force.
public struct ParktestRun: Sendable {
    public var run: Run
    /// It took too long, so it was asked to stop, as with Ctrl-C.
    public var wasAskedToStop: Bool
    /// It needed more time than `check.parktestStops` to end after that, or after Ctrl-C.
    public var stoppedLate: Bool

    public init(run: Run, wasAskedToStop: Bool = false, stoppedLate: Bool = false) {
        self.run = run
        self.wasAskedToStop = wasAskedToStop
        self.stoppedLate = stoppedLate
    }
}

/// What `omnipark-check many` needs besides. Tests use one with invented windows.
@MainActor public protocol CrowdedDesk: Desk {
    /// Somebody pressed Ctrl-C. The test applications are then closed already, or will be in a moment.
    var wasStopped: Bool { get }
    /// `parktest` starts no test while it has saved positions. Nil if macOS does not say.
    var parktestHasSavedPositions: Bool? { get }
    /// Starts `parktest restore` in any folder: the `parktest` that this check uses, installed or not.
    var restoreCommand: String { get }
    /// Every running `parktest`, also one that somebody started by hand. Nil if macOS does not say.
    var parktestPids: Set<Int32>? { get }
    /// The application that this command runs in. `parktest` leaves its windows alone. Nil if it was not found.
    var terminalPid: Int32? { get }
    /// What macOS calls the running applications and the displays, and the paths that the tools print.
    var printableNames: Set<String> { get }
    /// Goes on while the Mac sleeps.
    var now: Duration { get }
    /// Straight from CoreGraphics, because `screens` can be late while the displays change.
    var physicalDisplays: [CGRect] { get }
    /// Mirrored ones too.
    var displayStates: [DisplayState] { get }
    /// Nil if it is not there.
    var parkingDisplay: CGRect? { get }
    /// In bytes. Nil if macOS does not say.
    func windowSystemMemory() -> Int?
    /// The numbers and places of the ordinary windows on the ordinary layer, as the application itself reports
    /// them: no dialog, helper, minimized or fullscreen window. Nil if it did not answer.
    func ordinaryWindows(of pid: Int32) -> [Int: CGRect]?

    /// Starts one test application for each count. Gives the windows that each one says it has opened.
    func openMany(_ counts: [Int], at frames: [CGRect], title: String) -> [[Int]]
    /// Moves test windows and no others. False if an application did not answer.
    func move(_ places: [Int: CGPoint]) -> Bool
    /// Calls `look` again and again until it ends, however long that takes. After `limit`, asks it to stop. Calls
    /// `stillRuns` if it does not end in time after that, and for every further Ctrl-C.
    func parktest(_ arguments: [String], limit: Duration, look: () -> Void, stillRuns: () -> Void) -> ParktestRun
}
