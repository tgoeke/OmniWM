import CoreGraphics

/// Decides when a window has stopped moving after it opens. macOS or a window manager
/// can still correct its position shortly after it appears.
public struct SettlingRule: Sendable {
    private let readingsNeeded: Int
    private var last: CGRect?
    private var equalReadings = 0

    public init(readingsNeeded: Int) { self.readingsNeeded = readingsNeeded }

    /// Call with each new reading. True once the last few were all the same.
    public mutating func isSettled(at frame: CGRect) -> Bool {
        equalReadings = frame == last ? equalReadings + 1 : 1
        last = frame
        return equalReadings >= readingsNeeded
    }
}
