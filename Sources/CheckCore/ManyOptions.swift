/// The options of `omnipark-check many`.
public struct ManyOptions: Equatable, Sendable {
    public static let windowRange = 4...200

    public var windows = Self.windowRange.upperBound
    /// Leaves the test windows open after the check until Ctrl-C, for the crash test.
    public var keepOpen = false

    public struct Bad: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    public init(_ arguments: [String]) throws(Bad) {
        var seen: Set<String> = []
        var rest = arguments[...]
        while let option = rest.popFirst() {
            guard ["--windows", "--keep-open"].contains(option) else { throw Bad(description: "unknown option \(option)") }
            guard seen.insert(option).inserted else { throw Bad(description: "\(option) is given twice") }
            if option == "--keep-open" {
                keepOpen = true
                continue
            }
            guard let number = rest.popFirst().flatMap({ Int($0) }), Self.windowRange.contains(number) else {
                throw Bad(
                    description: "--windows must be followed by a whole number from \(Self.windowRange.lowerBound) "
                        + "to \(Self.windowRange.upperBound)")
            }
            windows = number
        }
    }
}
