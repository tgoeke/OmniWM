import CoreGraphics

/// All rectangles are in Core Graphics coordinates (origin at the main display's top left, y down) unless a name says Cocoa.
public enum Geometry {
    /// Converts between Core Graphics and Cocoa coordinates. The same formula works in both directions.
    public static func flip(_ r: CGRect, mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: mainDisplayHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Size of the shared part, or zero if there is none.
    public static func overlap(_ a: CGRect, _ b: CGRect) -> CGSize {
        let width = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let height = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        return width > 0 && height > 0 ? CGSize(width: width, height: height) : .zero
    }

    public static func isClose(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 1) -> Bool {
        isClose(a.origin, b.origin, tolerance: tolerance) && isClose(a.size, b.size, tolerance: tolerance)
    }

    public static func isClose(_ a: CGPoint, _ b: CGPoint, tolerance: CGFloat = 1) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
    }

    public static func isClose(_ a: CGSize, _ b: CGSize, tolerance: CGFloat = 1) -> Bool {
        abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    public static func describe(_ r: CGRect) -> String {
        "(\(Int(r.minX.rounded())), \(Int(r.minY.rounded()))) \(Int(r.width.rounded()))x\(Int(r.height.rounded()))"
    }
}

public enum ParkingSpot {
    /// The outer corner where the parking display goes, as its top-left position.
    ///
    /// It is the bottom-right corner of the display with the largest `maxX + maxY`. Nothing can lie below and to the right
    /// of that corner: such a display would have a larger sum. So the parking display, and any window extending right and
    /// down from it, clears every physical display in any arrangement.
    public static func origin(physical: [CGRect]) -> CGPoint? {
        physical.max { $0.maxX + $0.maxY < $1.maxX + $1.maxY }.map { CGPoint(x: $0.maxX, y: $0.maxY) }
    }

    /// True if the parking display overlaps no physical display and shares no stretch of edge that the pointer could cross.
    public static func isIsolated(_ parking: CGRect, from physical: [CGRect]) -> Bool {
        physical.allSatisfy { display in
            let width = min(parking.maxX, display.maxX) - max(parking.minX, display.minX)
            let height = min(parking.maxY, display.maxY) - max(parking.minY, display.minY)
            return width < 0 || height < 0 || (width == 0 && height == 0)
        }
    }

    /// Where to put a parked window. The gap at the top keeps it below that display's menu bar; the excess goes right and down.
    public static func windowOrigin(index: Int, parking: CGRect) -> CGPoint {
        let step = CGFloat(index % 10) * 24
        return CGPoint(x: parking.minX + 16 + step, y: parking.minY + 48 + step)
    }

    /// True if the window is on the parking display and no part of it is on a physical display.
    public static func holds(_ window: CGRect, parking: CGRect, physical: [CGRect]) -> Bool {
        Geometry.overlap(window, parking) != .zero && physical.allSatisfy { Geometry.overlap(window, $0) == .zero }
    }
}

public enum Reachability {
    /// A visible piece at least this large in both directions can be grabbed. An OmniWM edge sliver is 1 point wide.
    public static let grip: CGFloat = 40

    /// `usable` is each physical display without its menu bar and Dock. OmniWM parks windows at the edge of that area, so a
    /// window parked beside a Dock overlaps the display by the Dock's width, but only behind the Dock.
    public static func isReachable(_ window: CGRect, usable: [CGRect], parking: CGRect?) -> Bool {
        guard window.width > 0, window.height > 0 else { return false }
        let pieces = usable.map { Geometry.overlap(window, $0) }
        let visible = pieces.reduce(0) { $0 + $1.width * $1.height }
        if let parking {
            let parked = Geometry.overlap(window, parking)
            if parked.width * parked.height > visible { return false }
        }
        // The second test is for windows smaller than the grip.
        return pieces.contains { $0.width >= grip && $0.height >= grip } || visible >= window.width * window.height / 2
    }
}
