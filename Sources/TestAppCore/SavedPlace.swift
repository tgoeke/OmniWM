import Foundation
import OmniSpaceParkSettings

/// Whether a file with saved positions is there. `parktest` and `ospark-check` look in the same way, so that they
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
            let error = errno
            self = error != ENOENT ? .unknown(reason: Self.reason(error))
                : Folders.isBehindBrokenLink(folder) ? .unknown(reason: "a link to their folder leads to nothing") : .absent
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

    public static func reason(_ error: Int32) -> String {
        [EACCES, EPERM].contains(error) ? "this account may not open it" : "macOS gave error \(error)"
    }
}
