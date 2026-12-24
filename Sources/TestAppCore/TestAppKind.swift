/// The four applications. `Scripts/make-test-apps.sh` uses the same names and IDs.
public enum TestAppKind: String, CaseIterable, Sendable {
    case windows, frozen, fighter, reopener

    public init?(bundleID: String) {
        guard let kind = Self.allCases.first(where: { $0.bundleID == bundleID }) else { return nil }
        self = kind
    }

    public var name: String { "Omnipark Test \(rawValue.capitalized)" }
    public var bundleID: String { "io.github.tgoeke.omnipark.test-\(rawValue)" }

    public var usage: String {
        let own = switch self {
        case .windows: " [--state normal|minimized|hidden|fullscreen] [--title TEXT]"
        case .frozen: " --freeze SECONDS"
        case .fighter, .reopener: ""
        }
        return "Options:\(own) [--frame X,Y,WIDTH,HEIGHT] [--close-after SECONDS]"
    }
}
