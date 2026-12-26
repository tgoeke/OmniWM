import Foundation

/// Where these tools keep their files. No other code names these folders.
///
/// The folders `omnispacewm` are shared: other programs have files there too. The tools make one that is missing, and
/// never change one that is there. Only what is named here belongs to them.
public enum Folders {
    /// Whether the way to a missing file ends at a link to nothing. The link can lead to a disk that is not there now,
    /// so nobody knows whether the file exists.
    public static func isBehindBrokenLink(_ missing: String) -> Bool {
        var (place, about) = (missing, stat())
        while lstat(place, &about) != 0, errno == ENOENT, !["/", ""].contains(place) {
            place = (place as NSString).deletingLastPathComponent
        }
        return about.st_mode & S_IFMT == S_IFLNK && stat(place, &about) != 0
    }

    private static let shared = "omnispacewm"
    private static let own = "ospark"

    public static var settingsFile: String { URL.homeDirectory.path + "/.config/\(shared)/\(own).json" }
    public static var logs: String { URL.libraryDirectory.path + "/Logs/\(shared)/\(own)" }
    public static var savedPositions: String { URL.applicationSupportDirectory.path + "/\(shared)/\(own)" }
}
