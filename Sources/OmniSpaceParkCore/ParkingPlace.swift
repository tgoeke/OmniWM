import CoreGraphics

/// Where the parking display goes.
struct ParkingPlace: Equatable, Sendable {
    let frame: CGRect
    /// The display whose bottom right corner it touches.
    let neighbor: ConnectedDisplay

    /// Uses the bottom right corner that is farthest right and down. Any display that reaches to
    /// the right of it and below it would have such a corner farther out. So nothing is there, and
    /// a window of any size can extend that way. Nil if no display is connected.
    init?(beside displays: [ConnectedDisplay], size: CGSize = ParkingDisplay.size) {
        guard let neighbor = displays.max(by: { $0.frame.maxX + $0.frame.maxY < $1.frame.maxX + $1.frame.maxY })
        else { return nil }
        let frame = CGRect(origin: CGPoint(x: neighbor.frame.maxX, y: neighbor.frame.maxY), size: size)
        guard Self.touchesOneCornerOnly(frame, displays.map(\.frame)) else { return nil }
        self.frame = frame
        self.neighbor = neighbor
    }

    static func touchesOneCornerOnly(_ frame: CGRect, _ displays: [CGRect]) -> Bool {
        var corners: [CGPoint] = []
        for display in displays {
            let corner = CGPoint(x: max(frame.minX, display.minX), y: max(frame.minY, display.minY))
            let width = min(frame.maxX, display.maxX) - corner.x
            let height = min(frame.maxY, display.maxY) - corner.y
            if width < 0 || height < 0 { continue }
            guard width == 0, height == 0 else { return false }
            // Mirrored displays share their corners.
            if !corners.contains(corner) { corners.append(corner) }
        }
        return corners.count == 1
    }
}
