import CoreGraphics

/// Decides when Test Fighter puts its window back.
public struct FightRules: Sendable {
    /// The wait before each return. It keeps two fighting programs from looping at full speed.
    public static let pause = Duration.milliseconds(150)

    public let home: CGRect
    public private(set) var count = 0
    private var isReturning = false
    private var ownLanding: CGRect?

    public init(home: CGRect) {
        self.home = home
    }

    /// Call for every move. If the answer is true, wait for `pause`, move the window
    /// home, then call `returned(to:)`.
    public mutating func shouldReturn(from frame: CGRect) -> Bool {
        if isReturning || frame.isClose(to: home) { return false }
        if let ownLanding, frame.isClose(to: ownLanding) { return false }
        isReturning = true
        return true
    }

    /// Call instead of `returned(to:)` if the window could not be moved after the pause.
    public mutating func cancelReturn() {
        isReturning = false
    }

    /// `frame` is where the window landed. It differs from `home` if macOS changed the move.
    public mutating func returned(to frame: CGRect) {
        isReturning = false
        count += 1
        ownLanding = frame.isClose(to: home) ? nil : frame
    }
}
