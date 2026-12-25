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

/// What must be the same for a physical display before and after a check.
public struct DisplayState: Equatable, Sendable {
    /// Stays the same when the display is connected again.
    public var identity: String
    public var frame: CGRect
    /// Nil if macOS did not say which one is in use.
    public var mode: Mode?
    public var isMirror: Bool

    public struct Mode: Equatable, Sendable {
        var pixels: CGSize
        var refreshRate: Double

        public init(pixels: CGSize, refreshRate: Double) { (self.pixels, self.refreshRate) = (pixels, refreshRate) }
    }

    public init(identity: String, frame: CGRect, mode: Mode?, isMirror: Bool) {
        (self.identity, self.frame, self.mode, self.isMirror) = (identity, frame, mode, isMirror)
    }

    /// A mode that macOS did not give is not a change.
    fileprivate func isStill(_ old: DisplayState) -> Bool {
        var completed = self
        completed.mode = mode ?? old.mode
        return completed == old
    }

    fileprivate var text: String {
        let mode = mode.map { ", \($0.pixels.width.short) x \($0.pixels.height.short) pixels, \(CGFloat($0.refreshRate).short) Hz" }
        return "\(frame.text)\(mode ?? "")\(isMirror ? ", mirrored" : "")"
    }
}

extension [DisplayState] {
    /// What is not as it was. Two displays can have the same identity, so each one is matched only once.
    func changes(since start: [DisplayState]) -> [String] {
        var others = self
        func take(_ isMatch: (DisplayState) -> Bool) -> DisplayState? {
            others.firstIndex(where: isMatch).map { others.remove(at: $0) }
        }
        let changed = start.filter { old in take { $0.isStill(old) } == nil }
        return changed.map { old in
            "a physical display went from \(old.text) to "
                + (take { $0.identity == old.identity }?.text ?? "not connected")
        } + others.map { "a physical display was connected, \($0.text)" }
    }
}

extension [Screen] {
    func areOutOfReach(_ window: CGRect) -> Bool { !contains { $0.shows(window) } }

    /// Also true for a small window that lies across two displays, with less than a usable piece on each.
    func haveInView(_ window: CGRect) -> Bool {
        let rounding = 1.0
        let shown = filter { !$0.isParking }.map { $0.usable.intersection(window) }.filter { !$0.isNull }
            .map { $0.width * $0.height }.reduce(0, +)
        return !areOutOfReach(window) || shown >= window.width * window.height - rounding
    }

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
    /// A faulty application can give a place that no whole number can hold.
    fileprivate var short: String { Int(exactly: self).map(String.init) ?? "\(self)" }
}
