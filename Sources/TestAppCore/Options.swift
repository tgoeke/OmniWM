import CoreGraphics

public enum WindowState: String, CaseIterable, Sendable {
    case normal, minimized, hidden, fullscreen
}

public struct OptionError: Error, Equatable, CustomStringConvertible {
    public let description: String
}

public struct Options: Equatable, Sendable {
    public static let freezeRange = 1...60

    /// Measured from the top left corner of the main display, as in the macOS window list.
    public var frame = CGRect(x: 100, y: 100, width: 480, height: 320)
    public var state = WindowState.normal
    public var title: String?
    public var freezeSeconds: Int?
    public var closeAfterSeconds: Int

    public init(kind: TestAppKind, arguments: [String], longestRun: Int) throws(OptionError) {
        closeAfterSeconds = longestRun
        var seen: Set<String> = []
        var rest = arguments[...]
        while let option = rest.popFirst() {
            let known = switch option {
            case "--frame", "--close-after": true
            case "--state", "--title": kind == .windows
            case "--freeze": kind == .frozen
            default: false
            }
            guard known else { throw OptionError(description: "unknown option \(option)") }
            guard seen.insert(option).inserted else {
                throw OptionError(description: "\(option) is given twice")
            }
            guard let value = rest.popFirst() else {
                throw OptionError(description: "\(option) needs a value")
            }
            switch option {
            case "--frame": frame = try Self.frame(value)
            case "--state":
                guard let wanted = WindowState(rawValue: value) else {
                    throw OptionError(description: "--state must be normal, minimized, hidden or fullscreen")
                }
                state = wanted
            case "--title":
                guard (1...200).contains(value.count) else {
                    throw OptionError(description: "--title must have 1 to 200 characters")
                }
                title = value
            case "--freeze": freezeSeconds = try Self.wholeNumber(option, value, Self.freezeRange)
            default: closeAfterSeconds = try Self.wholeNumber(option, value, 1...longestRun)
            }
        }
        if kind == .frozen, freezeSeconds == nil {
            throw OptionError(description: "--freeze is required")
        }
    }

    private static func wholeNumber(
        _ option: String, _ value: String, _ range: ClosedRange<Int>
    ) throws(OptionError) -> Int {
        guard let number = Int(value), range.contains(number) else {
            throw OptionError(
                description: "\(option) must be a whole number from \(range.lowerBound) to \(range.upperBound)")
        }
        return number
    }

    private static func frame(_ value: String) throws(OptionError) -> CGRect {
        let parts = value.split(separator: ",", omittingEmptySubsequences: false).map { Int($0) }
        let position = -100_000...100_000
        guard parts.count == 4,
            let x = parts[0], let y = parts[1], let width = parts[2], let height = parts[3],
            position.contains(x), position.contains(y),
            (200...10_000).contains(width), (100...10_000).contains(height)
        else {
            throw OptionError(
                description: "--frame must be X,Y,WIDTH,HEIGHT in whole points, at least 200 wide and 100 high")
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
