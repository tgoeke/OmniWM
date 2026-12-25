import CoreGraphics

/// One display at one moment, as CoreGraphics describes it.
public struct ConnectedDisplay: Equatable, Sendable {
    /// What must be the same before and after a test.
    public struct State: Equatable, Sendable {
        /// In points, measured down from the top left corner of the main display.
        public var frame: CGRect
        public var pixels: CGSize
        /// Zero if macOS does not report it.
        public var refreshRate: Double
        public var isMirror: Bool

        public init(frame: CGRect, pixels: CGSize, refreshRate: Double, isMirror: Bool) {
            self.frame = frame
            self.pixels = pixels
            self.refreshRate = refreshRate
            self.isMirror = isMirror
        }

        /// Works for a rotated display too.
        public var scale: Double {
            max(pixels.width, pixels.height) / max(frame.width, frame.height, 1)
        }

        func isOnlyMoved(from other: State) -> Bool {
            var here = self
            here.frame.origin = other.frame.origin
            return here == other
        }
    }

    /// For CoreGraphics. It can change when the display is connected again.
    public var id: UInt32
    /// Stays the same when the display is connected again. See `tellingApart` for the exception.
    public var key: String
    public var name: String
    public var vendor: UInt32
    public var product: UInt32
    public var serial: UInt32
    public var isMain: Bool
    public var state: State
    /// False if macOS gave no name, so that `name` is only a label.
    public var hasName: Bool
    /// False if macOS did not say which resolution and refresh rate are in use.
    public var hasMode: Bool

    public init(
        id: UInt32, key: String, name: String, vendor: UInt32, product: UInt32, serial: UInt32, isMain: Bool,
        state: State, hasName: Bool = true, hasMode: Bool = true
    ) {
        self.id = id
        self.key = key
        self.name = name
        self.vendor = vendor
        self.product = product
        self.serial = serial
        self.isMain = isMain
        self.state = state
        self.hasName = hasName
        self.hasMode = hasMode
    }

    public var frame: CGRect { state.frame }

    /// While displays change, macOS can fail to give a resolution. That alone is not a change.
    func completed(from earlier: [ConnectedDisplay]) -> ConnectedDisplay {
        guard !hasMode, let known = earlier.first(where: { $0.key == key })?.state,
            known.frame.size == frame.size
        else { return self }
        var display = self
        display.state.pixels = known.pixels
        display.state.refreshRate = known.refreshRate
        return display
    }

    /// The serial number is left out, because `gather-windows` does not compare it either.
    var hasParkingNumbers: Bool { vendor == ParkingDisplay.vendor && product == ParkingDisplay.product }
}

public struct DisplayReading: Equatable, Sendable {
    /// Since the program started.
    public var time: Duration
    /// Nil if macOS could not list them.
    public var displays: [ConnectedDisplay]?

    public init(time: Duration, displays: [ConnectedDisplay]?) {
        self.time = time
        self.displays = displays
    }
}

typealias Arrangement = [String: ConnectedDisplay.State]

extension [ConnectedDisplay] {
    /// Every display except our own parking display.
    var physical: [ConnectedDisplay] { filter { !$0.hasParkingNumbers } }

    /// The identifiers that macOS gives to more than one of these displays.
    public var sharedKeys: Set<String> { Set(Dictionary(grouping: self, by: \.key).filter { $1.count > 1 }.keys) }

    /// Only their place tells displays with the same identifier apart, so it becomes a part of the key. If such
    /// a display moves, it counts as another one, because nobody can know which of them it is.
    public func tellingApart(_ shared: Set<String>) -> [ConnectedDisplay] {
        var earlier: [String: Int] = [:]
        return map { display in
            guard shared.contains(display.key) else { return display }
            var display = display
            // A mirrored display is at the same place as the other one.
            display.key += "\(String.placeInKey)\(display.frame.minX), \(display.frame.minY)"
                + (display.state.isMirror ? ", mirrored" : "")
            // Two mirrors of one display are counted, so that it shows if one leaves.
            let count = earlier[display.key, default: 0] + 1
            earlier[display.key] = count
            if count > 1 { display.key += ", number \(count)" }
            return display
        }
    }

    /// A display with the same identifier can be connected later. The one that is still at a known place, by key,
    /// then keeps the key that it had alone. Earlier places come first.
    func recognizing(_ places: [(key: String, frame: CGRect)]) -> [ConnectedDisplay] {
        var displays = self
        for place in places where !displays.contains(where: { $0.key == place.key }) {
            let same = displays.indices.filter {
                displays[$0].key.sharedKey == place.key && displays[$0].frame == place.frame
            }
            // A mirrored one is at the same place.
            guard let index = same.first(where: { !displays[$0].state.isMirror }) ?? same.first else { continue }
            displays[index].key = place.key
        }
        return displays
    }

    var arrangement: Arrangement { Dictionary(map { ($0.key, $0.state) }, uniquingKeysWith: { first, _ in first }) }
}

extension String {
    fileprivate static let placeInKey = " at "

    /// The identifier in a key that `tellingApart` made. Nil for any other key.
    var sharedKey: String? { range(of: Self.placeInKey).map { String(self[..<$0.lowerBound]) } }
}

extension Arrangement {
    func isOnlyMoved(from other: Arrangement) -> Bool {
        keys == other.keys && allSatisfy { key, state in other[key].map(state.isOnlyMoved) ?? false }
    }
}

/// A physical display that was not as it was at the start.
struct Shift: Equatable, Sendable {
    var original: ConnectedDisplay
    /// The state farthest from the original one. Nil if the display was gone.
    var seen: ConnectedDisplay.State?
    var latest: ConnectedDisplay.State?
    var start: Duration
    /// Nil as long as it is not back.
    var end: Duration?
    /// What `parktest` was doing to its own display when this began. Nil means nothing.
    var step: DisplayStep?
    /// The same for a further change, if this began when `parktest` was doing nothing.
    var laterStep: DisplayStep?
    var wasPutBack = false

    /// Displays can vanish and return when the Mac wakes. Nobody changed them.
    var isOnlySleep: Bool { step == .sleeping && laterStep == nil && end != nil }
}

enum DisplayStep: Sendable {
    case adding, placing, removing
    /// Not a step of `parktest`: the Mac slept, or woke a moment ago.
    case sleeping

    var isOurs: Bool { self != .sleeping }
}

/// Compares every reading of the displays with the start.
struct DisplayWatch: Sendable {
    let start: [ConnectedDisplay]
    private(set) var shifts: [Shift] = []

    init(start: [ConnectedDisplay]) {
        self.start = start
    }

    mutating func note(_ displays: [ConnectedDisplay], at time: Duration, during step: DisplayStep?) {
        for original in start {
            let state = displays.first { $0.key == original.key }?.state
            let open = shifts.firstIndex { $0.original.key == original.key && $0.end == nil }
            if state == original.state {
                if let open { shifts[open].end = time }
            } else if let open {
                if let step, step != shifts[open].step, state != shifts[open].latest,
                    shifts[open].step?.isOurs != true, shifts[open].laterStep?.isOurs != true
                {
                    shifts[open].laterStep = step
                }
                shifts[open].latest = state
                if let state, state.distance(from: original.state) >= shifts[open].seen?.distance(from: original.state) ?? 0 {
                    shifts[open].seen = state
                }
            } else {
                shifts.append(Shift(original: original, seen: state, latest: state, start: time, step: step))
            }
        }
    }

    /// The displays among these that are not in their place, as positions in `shifts`.
    func open(among keys: [String]) -> [Int] {
        shifts.indices.filter { shifts[$0].end == nil && keys.contains(shifts[$0].original.key) }
    }

    /// Counts only the displays that are in their place now.
    mutating func notePutBack(_ asked: [Int]) {
        for index in asked where open(among: [shifts[index].original.key]).isEmpty { shifts[index].wasPutBack = true }
    }
}

extension ConnectedDisplay.State {
    fileprivate func distance(from other: Self) -> CGFloat { frame.distance(from: other.frame) }
}

extension CGRect {
    /// The largest difference in position, across or down.
    func distance(from other: CGRect) -> CGFloat { max(abs(minX - other.minX), abs(minY - other.minY)) }

    func isWithinOnePoint(of other: CGRect) -> Bool {
        distance(from: other) <= 1 && abs(width - other.width) <= 1 && abs(height - other.height) <= 1
    }

    func sharedArea(with other: CGRect) -> CGFloat {
        let shared = intersection(other)
        return shared.isNull ? 0 : shared.width * shared.height
    }

    /// Without a toolbar.
    var titleBar: CGRect { divided(atDistance: 28, from: .minYEdge).slice }

    /// Touching at an edge is not enough.
    func covers(_ other: CGRect) -> Bool {
        let shared = intersection(other)
        return !shared.isNull && shared.width > 0 && shared.height > 0
    }
}

extension [Display] {
    private static let rounding = 1.0

    /// How much of the window is in view, without what the menu bar and the Dock cover.
    private func shownArea(of window: CGRect) -> CGFloat {
        // Mirrored displays have the same frame and count once. AppKit may know the usable area of only one.
        var areas: [(frame: CGRect, usable: CGRect)] = []
        for display in self {
            if let index = areas.firstIndex(where: { $0.frame == display.frame }) {
                areas[index].usable = areas[index].usable.intersection(display.usable)
            } else {
                areas.append((display.frame, display.usable))
            }
        }
        return areas.reduce(0) { $0 + $1.usable.sharedArea(with: window) }
    }

    /// Whether the window is wholly in view, with its title bar.
    func showAll(of window: CGRect) -> Bool { shownArea(of: window) >= window.width * window.height - Self.rounding }

    /// Whether these displays show as much of the window as others did of `original`, and as much of its title
    /// bar, which is needed to move it. A window can have been on two displays, and one of them can be gone.
    func show(_ window: CGRect, asMuchAs original: CGRect, on before: [Display]) -> Bool {
        shownArea(of: window) >= before.shownArea(of: original) - Self.rounding
            && shownArea(of: window.titleBar) >= before.shownArea(of: original.titleBar) - Self.rounding
    }
}
