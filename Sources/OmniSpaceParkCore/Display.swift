import CoreGraphics

/// How our own parking display is recognized. Real vendor numbers come from three letters
/// packed into 15 bits, so a 16-bit number with the top bit set belongs to no real vendor.
public enum ParkingDisplay {
    public static let vendor: UInt32 = 0xD0B7
    public static let product: UInt32 = 0x6F70
    public static let serial: UInt32 = 0x4F57
    /// For people. Tools compare the numbers.
    public static let name = "OmniSpaceWM Parking"
    /// macOS shortens a window that is higher than the usable area of its display, so this is higher than any
    /// display of the owner. A window that is wider keeps its width.
    public static let size = CGSize(width: 1920, height: 3900)
}

/// Every rectangle is in points, measured down from the top left corner of the main display.
public struct Display: Equatable, Sendable {
    public var vendor: UInt32
    public var product: UInt32
    public var isMain: Bool
    public var frame: CGRect
    /// The frame without the menu bar and the Dock.
    public var usable: CGRect

    public init(vendor: UInt32, product: UInt32, isMain: Bool, frame: CGRect, usable: CGRect) {
        self.vendor = vendor
        self.product = product
        self.isMain = isMain
        self.frame = frame
        self.usable = usable
    }

    public var isParking: Bool { vendor == ParkingDisplay.vendor && product == ParkingDisplay.product }

    /// Whether this display shows a piece of the window that is large enough to use.
    public func reaches(_ window: CGRect) -> Bool {
        let piece = window.intersection(usable)
        guard !isParking, !piece.isNull else { return false }
        let rounding = 0.01
        return piece.width + rounding >= min(Reach.smallestPiece, window.width)
            && piece.height + rounding >= min(Reach.smallestPiece, window.height)
    }
}

public enum Reach {
    /// A visible piece must be this wide and this high, in points.
    public static let smallestPiece: CGFloat = 100
}

extension [Display] {
    public func reach(_ window: CGRect) -> Bool { contains { $0.reaches(window) } }

    /// Also true for a small window that lies across two displays, with less than a usable piece on each.
    func haveInView(_ window: CGRect) -> Bool { reach(window) || filter { !$0.isParking }.showAll(of: window) }

    /// Where windows go: the main display, or the largest visible one if the main one is for parking.
    public var target: Display? {
        let visible = filter { !$0.isParking }
        return visible.first(where: \.isMain)
            ?? visible.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
}

extension CGRect {
    /// Converts from AppKit, which measures up from the bottom of the main display.
    public func fromAppKit(mainDisplayHeight: CGFloat) -> CGRect {
        CGRect(x: minX, y: mainDisplayHeight - maxY, width: width, height: height)
    }

    func isClose(to other: CGRect) -> Bool {
        hasOrigin(of: other) && hasSize(of: other)
    }

    func hasOrigin(of other: CGRect) -> Bool {
        abs(minX - other.minX) <= 2 && abs(minY - other.minY) <= 2
    }

    func hasSize(of other: CGRect) -> Bool {
        abs(width - other.width) <= 2 && abs(height - other.height) <= 2
    }

    /// Wholly on the usable area at the size that was asked for. Some applications round a size, for example
    /// a terminal to whole characters.
    func fits(_ target: CGRect, in usable: CGRect) -> Bool {
        let sizeRounding: CGFloat = 20
        return isInside(usable)
            && abs(width - target.width) <= sizeRounding && abs(height - target.height) <= sizeRounding
    }

    func isInside(_ other: CGRect) -> Bool { other.insetBy(dx: -1, dy: -1).contains(self) }
}
