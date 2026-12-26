import CoreGraphics
import Foundation
import OmniSpaceParkSettings
import Synchronization

/// Where a log goes. It never fails.
public protocol LogWriter: Sendable {
    /// Takes the text and returns at once.
    func write(_ text: String)
    /// Waits until everything is written, but holds up the run only for a short time.
    func catchUp()
    /// Says in one line what is missing. Nil if everything was written.
    func close() -> String?
}

/// The log of one run: takes events, hands each on at once, and names the known cases among them.
/// Nothing here can change what a run does.
public final class RunLog: Sendable {
    /// Either an interruption or the normal end wins, and the other one then does nothing.
    private enum Phase: Sendable {
        case running, interrupted
        /// The normal end has won: it changes the saved positions, writes its result, and has written it.
        case ending, finished, closed
    }

    /// Every log starts with this. Only files that do are printed or deleted.
    public static let marker = "omnipark log 5e0c8a41: "

    private struct State: Sendable {
        var cases: KnownCases?
        /// The place of each window that was written last. A window is missing until it was seen for the first
        /// time, and after each request, so that the next place is written even if it is the same.
        var places: [Int: CGRect?] = [:]
        var wasAsked: Set<Int> = []
        var lastInput = ""
        var looks: [Duration] = []
        var lookStart = Duration.zero
        var phase = Phase.running
        var hasEnded: Bool { phase != .running && phase != .ending }
    }

    private let writer: any LogWriter
    private let start: Date
    private let state: Mutex<State>

    /// `slowLook` is only for a run in which the known cases can happen. See `KnownCases`.
    public init(_ title: String, pid: Int32, to writer: any LogWriter, start: Date, slowLook: Duration? = nil) {
        self.writer = writer
        self.start = start
        state = Mutex(State(cases: slowLook.map { KnownCases(slowLook: $0, ownPid: pid) }))
        let time = start.formatted(date: .long, time: .standard)
        writer.write(Self.marker + Self.printable("\(title), process \(pid), started \(time)") + "\n")
    }

    /// Both times are measured from the start. `time` stands still while the Mac sleeps.
    func add(_ event: RunEvent, at time: Duration, onTheWall wall: Duration) {
        state.withLock { state in
            guard !state.hasEnded else { return }
            if let text = Self.text(event, at: time, &state) {
                // Only to the second, so that the log does not show how somebody types.
                let isInput = if case .input = event { true } else { false }
                let line = "\(clock(wall, exact: !isInput))  \(text)"
                if !isInput || state.lastInput != line { write(line) }
                if isInput { state.lastInput = line }
            }
            for line in state.cases?.note(event, at: time) ?? [] { write("\(clock(wall, exact: true))  \(line)") }
        }
    }

    /// Only for the moment after an application has answered. Before a request, the checks of the run would get old.
    func catchUp() { writer.catchUp() }

    /// Before the saved positions change. An interruption comes too late from then on. False if there was one.
    func beginEnding() -> Bool {
        state.withLock { state in
            if state.phase == .running { state.phase = .ending }
            return state.phase != .interrupted
        }
    }

    /// For a signal that ends the program at once. Nothing is asked of any window from then on. Whether the caller
    /// should end the program: not while the normal end or an earlier signal is doing that.
    public func interrupt(signal: Int32) -> Bool {
        let (isFirst, isClosed) = state.withLock { state in
            guard state.phase == .running else { return (false, state.phase == .closed) }
            state.phase = .interrupted
            let time = Duration(inSeconds: Date().timeIntervalSince(start))
            write("\(clock(time, exact: true))  The run was INTERRUPTED by signal \(signal), so it has no result")
            return (true, false)
        }
        if isFirst { _ = writer.close() }
        return isFirst || isClosed
    }

    /// The program ends in a moment.
    public var wasInterrupted: Bool { state.withLock { $0.phase == .interrupted } }

    /// Only the first call counts. Gives one line if there is no complete log.
    public func finish(_ result: String, status: Int32) -> String? {
        let isFirst = state.withLock { state in
            guard !state.hasEnded else { return false }
            state.phase = .finished
            for line in state.cases?.finish() ?? [] { write(line) }
            if state.cases?.isAnyNamed == false { write("No known case was seen.") }
            write("Result, with exit status \(status):\n\(result)")
            return true
        }
        guard isFirst else { return nil }
        defer { state.withLock { $0.phase = .closed } }
        return writer.close()
    }

    private func write(_ text: String) { writer.write(Self.printable(text) + "\n") }

    /// Without control characters, which a name could have.
    private static func printable(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            scalar.properties.generalCategory == .control && scalar != "\n" ? " " : scalar
        }))
    }

    private func clock(_ time: Duration, exact: Bool) -> String {
        let date = start.addingTimeInterval(time.inSeconds)
        let parts = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let text = String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        return exact ? text + String(format: ".%03d", (parts.nanosecond ?? 0) / 1_000_000) : text
    }

    /// Nil for an event that is not worth a line, or that only the known cases need.
    private static func text(_ event: RunEvent, at time: Duration, _ state: inout State) -> String? {
        switch event {
        case .said(let text): return "Printed: \(text)"
        case .asked(let window, let request, let from):
            state.places[window.id] = nil
            state.wasAsked.insert(window.id)
            let change = switch request {
            case .position(let point): "to move to \(point.text)"
            case .size(let size): "to take the size \(size.text)"
            }
            return "\(window.label): asked \(change). \(from.map { "It was last seen \($0.text)" } ?? "Its place is not known")"
        case .answered(let window, let time, let isAnswered):
            return "\(window.label): \(isAnswered ? "the request took" : "NO ANSWER after") \(time.logText)"
        case .place(let window, let place):
            let last = state.places.updateValue(place, forKey: window.id)
            guard last != .some(place), last != nil || state.wasAsked.contains(window.id) else { return nil }
            return "\(window.label): \(place.map { "it is \($0.text)" } ?? "macOS gives no place. It is closed, minimized or hidden")"
        case .input: return "A click or a key press"
        case .stopRequested: return "Asked to stop"
        case .displays(let displays, _, _):
            guard !displays.isEmpty else { return "macOS lists no display" }
            return "The displays changed: " + displays.map { "\($0.name) \($0.state.text)" }.joined(separator: "; ")
        case .displaysNotListed: return "macOS did not list the displays"
        case .displaysDiffer: return "The displays changed, or macOS did not list them"
        case .space: return "macOS changed to another Space"
        case .sleep(let duration): return duration.map { "The Mac slept for \($0.text)" } ?? "macOS announced sleep"
        case .lookBegan:
            state.lookStart = time
            return nil
        case .lookEnded:
            state.looks.append(time - state.lookStart)
            return nil
        case .watchEnded:
            defer { state.looks = [] }
            guard let longest = state.looks.max() else { return nil }
            return "Watched for late moves with \(state.looks.count) looks at all windows. The longest took \(longest.logText)"
        case .gaveUp(let window, let times):
            return "\(window.label): it moved away by itself \(times.times("time")) after it was back, so it is not asked to return any more"
        case .ended(let window, let end):
            let text = switch end {
            case .back: "back in its place"
            case .closed: "closed"
            case .left: "left in view where it moved itself"
            case .notInView: "not back. It is minimized, hidden or on another Space"
            case .notBack: "NOT back in its place"
            }
            return "\(window.label): at the end, \(text)"
        case .reported, .notReported, .answers, .lookedAtDisplays, .wanted: return nil
        }
    }
}

extension LoggedWindow {
    var label: String { "\(oneLineName), window \(number.map(String.init) ?? "of unknown number (\(id))")" }
    /// A name with a line break could look like another line of the log.
    var oneLineName: String { application.components(separatedBy: .newlines).joined(separator: " ") }
}

extension CGPoint {
    var text: String { "(\(x.text), \(y.text))" }
}

extension CGRect {
    var logText: String { "\(origin.text), \(size.text)" }
}

extension Duration {
    var logText: String { String(format: "%.3f seconds", inSeconds) }
}
