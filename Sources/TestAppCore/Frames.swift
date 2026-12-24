import CoreGraphics

extension CGRect {
    /// Converts between AppKit, which measures up from the bottom of the main display,
    /// and the window list, which measures down from its top. It works in both directions.
    public func flipped(mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(x: minX, y: mainDisplayHeight - maxY, width: width, height: height)
    }

    public func isClose(to other: CGRect) -> Bool {
        abs(minX - other.minX) <= 1 && abs(minY - other.minY) <= 1
            && abs(width - other.width) <= 1 && abs(height - other.height) <= 1
    }
}
