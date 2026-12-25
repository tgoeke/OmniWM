import CoreGraphics

/// One run of `parktest`, which is never ended by force.
public struct ParktestRun: Sendable {
    /// If it still runs, `status` means nothing.
    public var run: Run
    /// It took too long, so it was asked to stop, as with Ctrl-C.
    public var wasAskedToStop: Bool
    /// It did not end after that either, and was left alone.
    public var isStillRunning: Bool

    public init(run: Run, wasAskedToStop: Bool = false, isStillRunning: Bool = false) {
        self.run = run
        self.wasAskedToStop = wasAskedToStop
        self.isStillRunning = isStillRunning
    }
}

/// What `omnipark-check many` needs besides. Tests use one with invented windows.
@MainActor public protocol CrowdedDesk: Desk {
    /// Somebody pressed Ctrl-C. The test applications are then closed already, or will be in a moment.
    var wasStopped: Bool { get }
    /// `parktest` starts no test while it has saved positions.
    var parktestHasSavedPositions: Bool { get }
    /// Goes on while the Mac sleeps.
    var now: Duration { get }
    /// Straight from CoreGraphics, because `screens` can be late while the displays change.
    var physicalDisplays: [CGRect] { get }
    /// Nil if it is not there.
    var parkingDisplay: CGRect? { get }
    /// In bytes. Nil if macOS does not say.
    func windowSystemMemory() -> Int?

    /// Starts one test application for each count. Gives the windows that each one says it has opened.
    func openMany(_ counts: [Int], at frames: [CGRect], title: String) -> [[Int]]
    /// Moves test windows and no others. False if an application did not answer.
    func move(_ places: [Int: CGPoint]) -> Bool
    /// Calls `look` again and again until it ends. After `limit`, asks it to stop.
    func parktest(_ arguments: [String], limit: Duration, look: () -> Void) -> ParktestRun
}
