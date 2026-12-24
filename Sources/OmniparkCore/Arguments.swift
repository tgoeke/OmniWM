public struct UsageError: Error, Equatable, CustomStringConvertible {
    public var description: String
    public init(_ description: String) { self.description = description }
}

public struct GatherOptions: Equatable, Sendable {
    public var all = false, dryRun = false, force = false, help = false
    public init() {}

    public init(parsing arguments: [String]) throws {
        for argument in arguments {
            switch argument {
            case "--all": all = true
            case "--dry-run", "-n": dryRun = true
            case "--force": force = true
            case "--help", "-h": help = true
            default: throw UsageError("Unknown option: \(argument)")
            }
        }
    }
}

public enum ParkCommand: Equatable, Sendable {
    public struct Options: Equatable, Sendable {
        /// Extra minutes to leave the windows parked.
        public var holdMinutes: Double = 0
        /// Whether to put physical displays back if macOS shifts them when the new display appears.
        public var putBack = false
        public init(holdMinutes: Double = 0, putBack: Bool = false) { (self.holdMinutes, self.putBack) = (holdMinutes, putBack) }
    }

    case help, plan, restore
    case own(Options)
    case apps([String], Options)

    public static let maximumHold = 240.0

    public init(parsing arguments: [String]) throws {
        if arguments.contains("--help") || arguments.contains("-h") || arguments == ["help"] { self = .help; return }
        guard let name = arguments.first else { throw UsageError("Give a command.") }
        guard ["plan", "own", "apps", "restore"].contains(name) else { throw UsageError("Unknown command: \(name)") }
        var options = Options(), apps: [String] = []
        var rest = arguments.dropFirst()
        func value(_ option: String) throws -> String {
            guard let value = rest.popFirst(), !value.hasPrefix("--") else { throw UsageError("\(option) needs a value.") }
            return value
        }
        while let argument = rest.popFirst() {
            switch (argument, name) {
            case ("--hold", "own"), ("--hold", "apps"):
                guard let minutes = Double(try value(argument)), minutes > 0, minutes <= Self.maximumHold else {
                    throw UsageError("--hold needs a number of minutes, from more than 0 to \(Int(Self.maximumHold)).")
                }
                options.holdMinutes = minutes
            case ("--put-back", "own"), ("--put-back", "apps"):
                options.putBack = true
            case ("--apps", "apps"):
                apps += try value(argument).split(separator: ",").map { $0.trimmingWhitespace() }.filter { !$0.isEmpty }
            default:
                throw UsageError("Unknown option for \(name): \(argument)")
            }
        }
        switch name {
        case "plan": self = .plan
        case "restore": self = .restore
        case "own": self = .own(options)
        default:
            guard !apps.isEmpty else { throw UsageError("Name the applications, for example: --apps \"Notes,Slack\"") }
            self = .apps(apps, options)
        }
    }
}

extension Substring {
    fileprivate func trimmingWhitespace() -> String {
        String(drop { $0.isWhitespace }.reversed().drop { $0.isWhitespace }.reversed())
    }
}

public struct RunningApp: Equatable, Sendable {
    public var name: String, bundleID: String, pid: Int32
    public init(name: String, bundleID: String, pid: Int32) { (self.name, self.bundleID, self.pid) = (name, bundleID, pid) }

    /// Finds each named application by exact name or bundle ID, ignoring case.
    public static func resolve(_ queries: [String], among running: [RunningApp]) throws -> [RunningApp] {
        var found: [RunningApp] = []
        for query in queries {
            let key = query.lowercased()
            let matches = running.filter { $0.name.lowercased() == key || $0.bundleID.lowercased() == key }
            guard let match = matches.first else { throw UsageError("\(query) is not running. Open it yourself, then try again.") }
            guard matches.count == 1 else { throw UsageError("\(query) matches \(matches.count) running applications. Use a bundle ID.") }
            if !found.contains(match) { found.append(match) }
        }
        return found
    }
}
