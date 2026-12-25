import CoreGraphics

/// Chooses a place for each window, one after the other.
struct Placement {
    /// Leaves the title bar of the window behind in view.
    static let offset: CGFloat = 30

    let area: CGRect
    /// Since the places started again from the first one.
    private var placed: [CGRect] = []

    init(area: CGRect) {
        self.area = area
    }

    mutating func place(_ size: CGSize) -> CGRect {
        let fitted = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let (across, down) = (area.width - fitted.width, area.height - fitted.height)
        func frame(at step: Int) -> CGRect {
            // A window that is too high to go lower still goes to the side, and one that is too wide still goes
            // lower. Otherwise it could cover the ones before it completely.
            let distance = CGFloat(step) * Self.offset
            return CGRect(origin: area.origin, size: fitted).offsetBy(dx: min(distance, across), dy: min(distance, down))
        }
        // A large window after smaller ones can have no room at its own step, but at an earlier one.
        let room = Int(max(across, down) / Self.offset)
        if let step = stride(from: min(placed.count, room), through: 0, by: -1).first(where: { leavesTitleBars(frame(at: $0)) }) {
            placed.append(frame(at: step))
        } else {
            placed = [frame(at: 0)]
        }
        return placed[placed.count - 1]
    }

    /// Whether a piece of each earlier title bar, wide enough to click, stays in view with another window in front.
    private func leavesTitleBars(_ next: CGRect) -> Bool {
        placed.indices.allSatisfy { index in
            let bar = placed[index].divided(atDistance: Self.offset, from: .minYEdge).slice
            var pieces = [(from: bar.minX, to: bar.maxX)]
            for cover in placed[(index + 1)...] + [next] where cover.covers(bar) {
                pieces = pieces.flatMap { piece in
                    [(piece.from, min(piece.to, cover.minX)), (max(piece.from, cover.maxX), piece.to)]
                }
            }
            return pieces.contains { $0.to - $0.from >= min(Self.offset, bar.width) }
        }
    }
}
