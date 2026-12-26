import Foundation

/// Whether a file with saved positions is there. `parktest` and `omnipark-check` look in the same way, so that they
/// never disagree.
public enum SavedPlace {
    case present(stat), absent
    /// The reason goes on after "because".
    case unknown(reason: String)

    /// Never through a link as the folder, because the files behind it can be a copy that must stay as it is.
    public init(of file: String) {
        let folder = (file as NSString).deletingLastPathComponent
        var about = stat()
        guard lstat(folder, &about) == 0 else {
            self = errno == ENOENT ? Self.withoutFolder(folder) : .unknown(reason: Self.reason(errno))
            return
        }
        switch about.st_mode & S_IFMT {
        case S_IFDIR:
            if lstat(file, &about) == 0 {
                self = .present(about)
            } else {
                self = errno == ENOENT ? .absent : .unknown(reason: Self.reason(errno))
            }
        case S_IFLNK: self = .unknown(reason: "their folder is a link")
        default: self = .unknown(reason: "something else has the name of their folder")
        }
    }

    /// A link further up can lead to a disk that is not there now.
    private static func withoutFolder(_ folder: String) -> SavedPlace {
        var (place, about) = (folder, stat())
        while lstat(place, &about) != 0, errno == ENOENT, place != "/" {
            place = (place as NSString).deletingLastPathComponent
        }
        let isBroken = about.st_mode & S_IFMT == S_IFLNK && stat(place, &about) != 0
        return isBroken ? .unknown(reason: "a link to their folder leads to nothing") : .absent
    }

    public static func reason(_ error: Int32) -> String {
        [EACCES, EPERM].contains(error) ? "this account may not open it" : "macOS gave error \(error)"
    }
}
