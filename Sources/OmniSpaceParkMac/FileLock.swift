import Foundation
import OmniSpaceParkCore

/// macOS releases the lock when the program ends for any reason, even a crash. The file stays,
/// and means nothing by itself.
struct FileLock {
    let result: LockResult

    init(path: String) {
        let file = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard file >= 0 else {
            result = .failed
            return
        }
        if flock(file, LOCK_EX | LOCK_NB) == 0 {
            result = .taken
        } else {
            result = errno == EWOULDBLOCK ? .busy : .failed
            close(file)
        }
    }

    /// Does not depend on TMPDIR, which can differ between two terminals.
    static var parktestPath: String? {
        var folder = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &folder, folder.count) > 0 else { return nil }
        return String(decoding: folder.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            + "/omnipark-parktest.lock"
    }
}
