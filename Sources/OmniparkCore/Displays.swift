import CoreGraphics

/// What must not change on a physical display.
public struct DisplayState: Codable, Equatable, Sendable {
    public var uuid: String
    public var name: String
    public var bounds: CGRect
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var refreshRate: Double
    public var mode: Int32
    public var rotation: Double

    public init(uuid: String, name: String, bounds: CGRect, pixelWidth: Int, pixelHeight: Int, refreshRate: Double, mode: Int32,
                rotation: Double = 0) {
        (self.uuid, self.name, self.bounds) = (uuid, name, bounds)
        (self.pixelWidth, self.pixelHeight, self.refreshRate) = (pixelWidth, pixelHeight, refreshRate)
        (self.mode, self.rotation) = (mode, rotation)
    }

    public var summary: String {
        let hz = refreshRate == refreshRate.rounded() ? "\(Int(refreshRate))" : "\(refreshRate)"
        return "\(name): \(Geometry.describe(bounds)) points, \(pixelWidth)x\(pixelHeight) pixels, \(hz) Hz"
    }
}

public enum DisplayChange: Equatable, Sendable {
    case missing(String)
    case added(String)
    case moved(String, from: CGPoint, to: CGPoint)
    /// Size, mode, refresh rate or rotation.
    case mode(String)

    public var isMoveOnly: Bool { if case .moved = self { true } else { false } }

    public var summary: String {
        switch self {
        case let .missing(name): "\(name) disappeared"
        case let .added(name): "\(name) appeared"
        case let .moved(name, a, b): "\(name) moved from (\(Int(a.x)), \(Int(a.y))) to (\(Int(b.x)), \(Int(b.y)))"
        case let .mode(name): "\(name) changed size, mode, refresh rate or rotation"
        }
    }

    public static func between(_ before: [DisplayState], _ after: [DisplayState]) -> [DisplayChange] {
        let old = Dictionary(before.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        let new = Dictionary(after.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        var changes: [DisplayChange] = []
        for a in before {
            guard let b = new[a.uuid] else { changes.append(.missing(a.name)); continue }
            if a.bounds.origin != b.bounds.origin { changes.append(.moved(a.name, from: a.bounds.origin, to: b.bounds.origin)) }
            if a.bounds.size != b.bounds.size || a.pixelWidth != b.pixelWidth || a.pixelHeight != b.pixelHeight || a.mode != b.mode
                || abs(a.refreshRate - b.refreshRate) > 0.01 || a.rotation != b.rotation {
                changes.append(.mode(a.name))
            }
        }
        return changes + after.filter { old[$0.uuid] == nil }.map { .added($0.name) }
    }
}

/// Says when the displays are awake and have stopped changing, so that windows can be returned to them.
public struct SettleGate: Sendable {
    /// Seconds without a change that are enough if the displays are as they were at the start, and if they are not.
    /// Displays come back one at a time after a wake, so an incomplete set has to hold for longer.
    public static let steadyMatching = 3.0, steadyDifferent = 10.0

    private let before: [DisplayState]
    private var last: [DisplayState]?
    private var since: Double?
    private var sleepTime: Double?
    public private(set) var isSettled = false
    /// The displays are as they were at the start.
    public private(set) var isMatching = false

    public init(before: [DisplayState]) { self.before = before }

    /// `uptime` stops during sleep and `wall` does not, so a growing difference means that the Mac slept.
    @discardableResult
    public mutating func observe(_ displays: [DisplayState], asleep: Bool, uptime: Double, wall: Double) -> Bool {
        let slept = sleepTime.map { wall - uptime - $0 > 2 } ?? false
        let changed = last.map { !DisplayChange.between($0, displays).isEmpty } ?? true
        (sleepTime, last) = (wall - uptime, displays)
        isMatching = !displays.isEmpty && DisplayChange.between(before, displays).isEmpty
        if asleep || displays.isEmpty {
            since = nil
            isSettled = false
            return false
        }
        if slept || changed { since = nil }
        let start = since ?? uptime
        since = start
        isSettled = uptime - start >= (isMatching ? Self.steadyMatching : Self.steadyDifferent)
        return isSettled
    }

    /// True once the time is up and the displays are awake, settled and as they were. The time can run out during sleep.
    public func mayEndWatch(elapsed: Double, of seconds: Double) -> Bool { elapsed >= seconds && isSettled && isMatching }
}

/// Separates a lasting problem from the seconds after a wake, when displays come back one at a time.
/// Times are uptime, which stops during sleep.
public struct SettleWatch: Sendable {
    public enum Verdict: Equatable, Sendable { case fine, waiting, lasting }
    private let settle: Double
    private var since: Double?

    public init(settle: Double) { self.settle = settle }

    public mutating func observe(problem: Bool, asleep: Bool, now: Double) -> Verdict {
        guard problem else { since = nil; return .fine }
        guard !asleep else { since = nil; return .waiting }
        let start = since ?? now
        since = start
        return now - start >= settle ? .lasting : .waiting
    }
}
