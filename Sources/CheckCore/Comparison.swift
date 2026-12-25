import CoreGraphics

/// What changed between two readings of the window list.
public struct Comparison: Sendable {
    struct Change: Sendable {
        var before: Window
        var after: Window
    }

    var moved: [Change] = []
    var closed: [Window] = []
    var opened: [Window] = []
    /// Still there, but minimized, hidden or on another Space. macOS also keeps some closed windows.
    var leftView: [Window] = []
    var cameIntoView: [Window] = []

    public init(before: [Window], after: [Window]) {
        var old = Dictionary(before.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        for window in after {
            guard let match = old[window.number], match.pid == window.pid else {
                if window.isOnScreen, window.looksReal { opened.append(window) }
                continue
            }
            old[window.number] = nil
            if window.isMenuBar || match.isMenuBar, !window.isOnScreen, !match.isOnScreen { continue }
            // A window of any size can move.
            if window.frame != match.frame, window.canBeSeen || match.canBeSeen {
                moved.append(Change(before: match, after: window))
            }
            guard window.looksReal || match.looksReal else { continue }
            if match.isOnScreen, !window.isOnScreen { leftView.append(window) }
            if !match.isOnScreen, window.isOnScreen { cameIntoView.append(window) }
        }
        closed = before.filter { old[$0.number] == $0 && $0.isOnScreen && $0.looksReal }
    }

    /// The result of `compare`. Test windows are listed, but do not change the exit status.
    public var report: CheckReport {
        let own = moved.filter { !$0.before.isTest }
        var lines = [own.isEmpty ? "No window moved or changed size." : "Moved or changed size:"]
        lines += own.map(\.line)
        lines += notes(aboutTests: false)

        let tests = moved.filter(\.before.isTest)
        let testLines = tests.map(\.line) + notes(aboutTests: true)
        if !testLines.isEmpty { lines += ["Test applications:"] + testLines }
        return CheckReport(lines: lines, status: own.isEmpty ? 0 : 1)
    }

    func notes(aboutTests: Bool) -> [String] {
        [("Closed", closed), ("Opened", opened), ("No longer in view", leftView), ("Now in view", cameIntoView)]
            .compactMap { what, windows in
                let counts = Dictionary(grouping: windows.filter { $0.isTest == aboutTests }, by: \.application)
                    .map { "\($0.key) \($0.value.count)" }.sorted()
                return counts.isEmpty ? nil : "\(what), not counted as moved: \(counts.joined(separator: ", "))"
            }
    }
}

extension Comparison.Change {
    var line: String { "  \(before.application): \(before.frame.text) to \(after.frame.text)" }
}

public struct CheckReport: Equatable, Sendable {
    public var lines: [String]
    public var status: Int32

    public init(lines: [String], status: Int32) {
        self.lines = lines
        self.status = status
    }
}
