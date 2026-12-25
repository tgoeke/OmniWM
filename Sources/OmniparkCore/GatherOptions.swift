public struct GatherOptions: Equatable, Sendable {
    public static let usage = """
        Usage: gather-windows [--all] [--dry-run] [--force]
          --all      move every ordinary window to the main display, not only those out of reach
          --dry-run  list what would move, and move nothing
          --force    run even if OmniWM is running
        """

    public struct Unknown: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    public var all = false
    public var dryRun = false
    public var force = false

    public init() {}

    public init(_ arguments: [String]) throws(Unknown) {
        for argument in arguments {
            switch argument {
            case "--all": all = true
            case "--dry-run": dryRun = true
            case "--force": force = true
            default: throw Unknown(description: "unknown option \(argument)")
            }
        }
    }

    /// How a log calls the run.
    public var logTitle: String {
        "gather-windows" + (all ? " --all" : "") + (dryRun ? " --dry-run" : "") + (force ? " --force" : "")
    }
}
