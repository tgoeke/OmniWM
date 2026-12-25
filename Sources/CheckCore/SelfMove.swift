import CoreGraphics

/// What `parktest` prints about a window that it returned several times, and that left its place by itself each time.
struct SelfMove {
    let application: String
    let frame: CGRect

    init?(_ line: String) {
        let pattern =
            #/(.+) moved its window back by itself [0-9]+ times?, so it was left there\. It is in view at \((-?[0-9.]+), (-?[0-9.]+)\), ([0-9.]+) x ([0-9.]+) points\./#
        guard let match = line.wholeMatch(of: pattern)?.output, let x = Double(match.2), let y = Double(match.3),
            let width = Double(match.4), let height = Double(match.5)
        else { return nil }
        application = String(match.1)
        frame = CGRect(x: x, y: y, width: width, height: height)
    }

    func isAbout(_ window: Window) -> Bool {
        window.application == application && window.frame.isWithinOnePoint(of: frame)
    }
}

extension CGRect {
    /// Also across two displays, but with no part past an edge.
    func isWhollyOn(_ displays: [CGRect]) -> Bool {
        let rounding = 1.0
        let shown = displays.map { $0.intersection(self) }.filter { !$0.isNull }.map { $0.width * $0.height }.reduce(0, +)
        return !isEmpty && shown >= width * height - rounding
    }
}
