import Foundation

public enum ParkingCommand: Equatable, Sendable {
    case plan
    case own(putBack: Bool)
    /// Names or bundle IDs.
    case apps([String], putBack: Bool)

    public static let usage = """
        Usage: parktest plan
               parktest own [--put-back]
               parktest apps --apps "NAME,NAME" [--put-back]
          plan        show the displays and where the parking display would go, and change nothing
          own         hide one test window from each display for 20 seconds
          apps        hide one window of each named application for 20 seconds
          --apps      names or bundle IDs, separated by commas
          --put-back  return a physical display that macOS moves because of the parking display
        """

    public struct Bad: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    public init(_ arguments: [String]) throws(Bad) {
        guard let command = arguments.first else { throw Bad(description: "expected plan, own or apps") }
        guard ["plan", "own", "apps"].contains(command) else {
            throw Bad(description: "unknown command \(command)")
        }
        var putBack = false
        var names: [String]?
        var rest = arguments.dropFirst()
        while let option = rest.popFirst() {
            switch option {
            case "--put-back" where command != "plan": putBack = true
            case "--apps" where command == "apps" && names == nil:
                names = (rest.popFirst() ?? "").split(separator: ",", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            default: throw Bad(description: "unknown option \(option)")
            }
        }
        switch command {
        case "plan": self = .plan
        case "own": self = .own(putBack: putBack)
        default:
            guard let names, !names.contains("") else {
                throw Bad(description: "--apps must be followed by names, such as \"Notes,Finder\"")
            }
            self = .apps(names, putBack: putBack)
        }
    }
}
