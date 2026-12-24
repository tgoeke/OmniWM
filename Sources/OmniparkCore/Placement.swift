import CoreGraphics

/// Chooses a place for each window, one after the other.
struct Placement {
    /// Leaves the title bar of the window behind in view.
    static let offset: CGFloat = 30

    let area: CGRect
    private var step: CGFloat = 0

    init(area: CGRect) {
        self.area = area
    }

    mutating func place(_ size: CGSize) -> CGRect {
        let fitted = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let room = min(area.width - fitted.width, area.height - fitted.height)
        if step * Self.offset > room { step = 0 }
        defer { step += 1 }
        return CGRect(origin: area.origin, size: fitted).offsetBy(dx: step * Self.offset, dy: step * Self.offset)
    }
}
