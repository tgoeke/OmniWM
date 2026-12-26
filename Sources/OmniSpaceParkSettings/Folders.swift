import Foundation

/// Where these tools keep their files. No other code names these folders.
///
/// The folders `omnispacewm` are shared: other programs have files there too. The tools make one that is missing, and
/// never change one that is there. Only what is named here belongs to them.
public enum Folders {
    private static let shared = "omnispacewm"
    private static let own = "ospark"

    public static var settingsFile: String { URL.homeDirectory.path + "/.config/\(shared)/\(own).json" }
    public static var logs: String { URL.libraryDirectory.path + "/Logs/\(shared)/\(own)" }
    public static var savedPositions: String { URL.applicationSupportDirectory.path + "/\(shared)/\(own)" }
}
