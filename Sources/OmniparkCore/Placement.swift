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
        let (across, down) = (area.width - fitted.width, area.height - fitted.height)
        // A window that is too high to go lower still goes to the side, and one that is too wide still goes
        // lower. Otherwise it could cover the ones before it completely.
        if step * Self.offset > max(across, down) { step = 0 }
        defer { step += 1 }
        return CGRect(origin: area.origin, size: fitted)
            .offsetBy(dx: min(step * Self.offset, across), dy: min(step * Self.offset, down))
    }
}
