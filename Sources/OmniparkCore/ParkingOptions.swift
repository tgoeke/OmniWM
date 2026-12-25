import Foundation

public enum ParkingCommand: Equatable, Sendable {
    case plan
    /// `hold` is in minutes.
    case own(putBack: Bool, hold: Int? = nil)
    /// Names or bundle IDs. Nil means every window but those of the terminal.
    case apps([String]?, putBack: Bool, hold: Int? = nil)
    case fightsBack(putBack: Bool)
    case reopens(putBack: Bool)
    case restore
    case settings

    public static let usage = """
        Usage: parktest plan
               parktest own [--hold MINUTES] [--put-back]
               parktest apps --apps "NAME,NAME" [--hold MINUTES] [--put-back]
               parktest apps --all [--hold MINUTES] [--put-back]
               parktest fights-back [--put-back]
               parktest reopens [--put-back]
               parktest restore
               parktest settings
          plan        show the displays and where the parking display would go, and change nothing
          own         hide one test window from each display for 20 seconds
          apps        hide one window of each named application for 20 seconds
          fights-back hide a test window that moves itself back, up to 10 times in 10 seconds
          reopens     quit a test application while its window is hidden, and open it again
          restore     return the windows that a killed parktest apps left hidden
          settings    list every wait and timeout, and the file that changes them
          --apps      names or bundle IDs, separated by commas
          --all       every ordinary window in view, except those of this terminal application
          --hold      keep the windows hidden for 1 to 60 minutes, or until Ctrl-C
          --put-back  return a physical display that macOS moves because of the parking display
        The times are the defaults.
        """

    public struct Bad: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    public init(_ arguments: [String]) throws(Bad) {
        guard let command = arguments.first else { throw Bad(description: "expected plan, own, apps, fights-back, reopens, restore or settings") }
        guard ["plan", "own", "apps", "fights-back", "reopens", "restore", "settings"].contains(command) else {
            throw Bad(description: "unknown command \(command)")
        }
        var putBack = false
        var names: [String]?
        var isAll = false
        var hold: Int?
        var rest = arguments.dropFirst()
        while let option = rest.popFirst() {
            switch option {
            case "--put-back" where !["plan", "restore", "settings"].contains(command): putBack = true
            case "--hold" where (command == "own" || command == "apps") && hold == nil:
                guard let minutes = rest.popFirst().flatMap({ Int($0) }), (1...60).contains(minutes) else {
                    throw Bad(description: "--hold must be followed by a whole number from 1 to 60")
                }
                hold = minutes
            case "--all" where command == "apps" && names == nil && !isAll: isAll = true
            case "--apps" where command == "apps" && names == nil && !isAll:
                names = (rest.popFirst() ?? "").split(separator: ",", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            default: throw Bad(description: "unknown option \(option)")
            }
        }
        switch command {
        case "plan": self = .plan
        case "own": self = .own(putBack: putBack, hold: hold)
        case "fights-back": self = .fightsBack(putBack: putBack)
        case "restore": self = .restore
        case "settings": self = .settings
        case "reopens": self = .reopens(putBack: putBack)
        default:
            guard isAll || names?.contains("") == false else {
                throw Bad(description: "apps needs --all, or --apps followed by names, such as \"Notes,Finder\"")
            }
            self = .apps(names, putBack: putBack, hold: hold)
        }
    }
}
