import CoreGraphics

/// A display. Every rectangle is in points, measured down from the top left corner of the main display.
///
/// The rules are written again here on purpose. If this used the code of `gather-windows`,
/// a mistake there would also hide itself from the check.
public struct Screen: Equatable, Sendable {
    /// The numbers of our own parking display.
    static let parkingVendor: UInt32 = 0xD0B7
    static let parkingProduct: UInt32 = 0x6F70
    /// A window can be used if a piece this wide and this high is in view.
    static let smallestPiece = 100.0

    public var frame: CGRect
    /// The frame without the menu bar and the Dock.
    public var usable: CGRect
    public var isMain: Bool
    public var isParking: Bool

    public init(frame: CGRect, usable: CGRect, isMain: Bool, vendor: UInt32 = 0, product: UInt32 = 0) {
        self.frame = frame
        self.usable = usable
        self.isMain = isMain
        isParking = Self.isParking(vendor: vendor, product: product)
    }

    public static func isParking(vendor: UInt32, product: UInt32) -> Bool {
        vendor == parkingVendor && product == parkingProduct
    }

    func shows(_ window: CGRect) -> Bool {
        let across = min(window.maxX, usable.maxX) - max(window.minX, usable.minX)
        let down = min(window.maxY, usable.maxY) - max(window.minY, usable.minY)
        let rounding = 0.01
        return !isParking && across + rounding >= min(Self.smallestPiece, window.width)
            && down + rounding >= min(Self.smallestPiece, window.height)
    }
}

extension [Screen] {
    func areOutOfReach(_ window: CGRect) -> Bool { !contains { $0.shows(window) } }

    /// A window on another Space is still within a display.
    func areWhollyBeside(_ window: CGRect) -> Bool { !contains { !$0.isParking && $0.frame.intersects(window) } }
}

extension CGRect {
    var text: String { "\(minX.short),\(minY.short) \(width.short) x \(height.short)" }

    func hasSameSize(as other: CGRect) -> Bool {
        abs(width - other.width) < 0.5 && abs(height - other.height) < 0.5
    }
}

extension CGFloat {
    fileprivate var short: String { self == rounded() ? "\(Int(self))" : "\(self)" }
}
