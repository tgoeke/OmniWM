import CoreGraphics

public enum Geometry {
    /// Core Graphics uses a top-left origin on the main display with y down. This is the only conversion.
    public static func fromCoreGraphics(_ r: CGRect, mainDisplayHeight: Double) -> Rect {
        let r = r.standardized
        return Rect(x: r.minX, y: mainDisplayHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Size of the intersection. Both values are zero when the rectangles do not intersect.
    public static func overlap(_ a: Rect, _ b: Rect) -> (width: Double, height: Double) {
        let width = min(a.maxX, b.maxX) - max(a.x, b.x)
        let height = min(a.maxY, b.maxY) - max(a.y, b.y)
        return width > 0 && height > 0 ? (width, height) : (0, 0)
    }
}
