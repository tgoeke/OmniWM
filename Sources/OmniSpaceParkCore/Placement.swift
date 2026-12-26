import CoreGraphics

/// Chooses a place for each window, one after the other.
struct Placement {
    /// Leaves the title bar of the window behind in view.
    static let offset: CGFloat = 30
    /// As much of a title bar as is easy to click.
    private static let titleBarHeight: CGFloat = 15

    let area: CGRect
    /// Since the places started again from the first one.
    private var bars: [TitleBar] = []

    /// The pieces of a title bar that no other window covers, if they are wide enough to click.
    private struct TitleBar {
        let frame: CGRect
        var pieces: [ClosedRange<CGFloat>]

        init(of window: CGRect) {
            frame = window.divided(atDistance: titleBarHeight, from: .minYEdge).slice
            pieces = [frame.minX...frame.maxX]
        }

        func covered(by window: CGRect) -> TitleBar {
            guard window.covers(frame) else { return self }
            let width = min(offset, frame.width)
            var rest = self
            // Pieces that are too small are dropped, so there are never many.
            rest.pieces = pieces.flatMap { piece in
                [(piece.lowerBound, min(piece.upperBound, window.minX)), (max(piece.lowerBound, window.maxX), piece.upperBound)]
                    .compactMap { from, to in to > from && to - from >= width ? from...to : nil }
            }
            return rest
        }
    }

    init(area: CGRect) {
        self.area = area
    }

    mutating func place(_ size: CGSize) -> CGRect {
        let fitted = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let (across, down) = (area.width - fitted.width, area.height - fitted.height)
        func frame(at distance: CGFloat) -> CGRect {
            // A window that is too high to go lower still goes to the side, and one that is too wide still goes
            // lower. Otherwise it could cover the ones before it completely.
            CGRect(origin: area.origin, size: fitted).offsetBy(dx: min(distance, across), dy: min(distance, down))
        }
        // A large window after smaller ones can have no room at its own step, but at an earlier one, or at the edge.
        let furthest = min(CGFloat(bars.count) * Self.offset, max(across, down))
        let steps = stride(from: 0, through: furthest, by: Self.offset).reversed() + [across, down].filter { $0 <= furthest }
        for step in steps {
            let next = frame(at: step)
            let covered = bars.map { $0.covered(by: next) }
            guard covered.allSatisfy({ !$0.pieces.isEmpty }) else { continue }
            bars = covered + [TitleBar(of: next)]
            return next
        }
        // Then straight to the side or down, in smaller steps.
        func isFree(_ next: CGRect) -> Bool { bars.allSatisfy { !$0.covered(by: next).pieces.isEmpty } }
        let small = Self.titleBarHeight
        let sideways = stride(from: small, through: across, by: small).map { CGPoint(x: $0, y: 0) }
        let lower = stride(from: small, through: down, by: small).map { CGPoint(x: 0, y: $0) }
        if let place = (lower + sideways).first(where: {
            isFree(CGRect(origin: area.origin, size: fitted).offsetBy(dx: $0.x, dy: $0.y))
        }) {
            let next = CGRect(origin: area.origin, size: fitted).offsetBy(dx: place.x, dy: place.y)
            bars = bars.map { $0.covered(by: next) } + [TitleBar(of: next)]
            return next
        }
        let first = frame(at: 0)
        bars = [TitleBar(of: first)]
        return first
    }
}
