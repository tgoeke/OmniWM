import CoreGraphics

/// Decides when Test Fighter puts its window back. A pause before each return keeps two fighting
/// programs from looping at full speed.
public struct FightRules: Sendable {
    public let home: CGRect
    public private(set) var count = 0
    private var isReturning = false
    private var ownLanding: CGRect?

    public init(home: CGRect) {
        self.home = home
    }

    /// Call for every move. If the answer is true, pause, move the window home, then
    /// call `returned(to:)`.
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

    /// The same, but counts only if the window moved. Gives the lines to print.
    public mutating func returned(from before: CGRect, to frame: CGRect) -> [String] {
        // One point is a move too, for example if something else put it almost back during the pause.
        guard frame != before else {
            isReturning = false
            // Something else can have put it back during the pause.
            if frame.isClose(to: home) { return [] }
            ownLanding = frame
            return ["macOS refused the return"]
        }
        returned(to: frame)
        let line = "moved back \(count)"
        guard ownLanding != nil else { return [line] }
        let numbers = [frame.minX, frame.minY, frame.width, frame.height].map { "\(Int($0.rounded()))" }
        return ["macOS changed the return to \(numbers.joined(separator: ","))", line]
    }
}
