import CoreGraphics
import Foundation

/// What a test saves before it moves a window, so that `parktest restore` can return the windows
/// after a crash. It has no field for a title.
struct SavedWindows: Codable, Equatable, Sendable {
    enum Command: String, Codable, Sendable {
        case own, apps
        case fightsBack = "fights-back"
        case reopens
    }

    struct Display: Codable, Equatable, Sendable {
        var key: String
        var name: String
        var frame: CGRect
    }

    struct Window: Codable, Equatable, Sendable {
        var application: String
        /// A process number can be used again. Together with the start of the process it cannot.
        var pid: Int32
        /// In microseconds since 1970.
        var processStart: Int
        /// Valid as long as the process runs.
        var number: Int
        var frame: CGRect
    }

    /// Higher after every change of the format, and of what a key looks like.
    static let currentVersion = 2

    var version = SavedWindows.currentVersion
    var command: Command
    var time: Date
    /// Differs after each start of the Mac. A changed clock does not change it.
    var macStart: String
    var displays: [Display]
    var windows: [Window]

    /// The windows of every other command close with it.
    var needsRestoring: Bool { command == .apps }

    /// The display that showed most of the window.
    func home(of window: Window) -> Display? {
        displays.max { $0.frame.sharedArea(with: window.frame) < $1.frame.sharedArea(with: window.frame) }
            .flatMap { $0.frame.covers(window.frame) ? $0 : nil }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Nil if the file is damaged or has another version.
    init?(_ data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let saved = try? decoder.decode(SavedWindows.self, from: data),
            saved.version == Self.currentVersion, !saved.displays.isEmpty, !saved.windows.isEmpty,
            (saved.displays.map(\.frame) + saved.windows.map(\.frame)).allSatisfy(\.isUsable),
            // As macOS numbers windows. Any other number would stop the program.
            saved.windows.allSatisfy({ CGWindowID(exactly: $0.number).map { $0 > 0 } ?? false }),
            Set(saved.windows.map(\.number)).count == saved.windows.count
        else { return nil }
        self = saved
    }

    init(command: Command, time: Date, macStart: String, displays: [ConnectedDisplay], windows: [Window]) {
        self.command = command
        self.time = time
        self.macStart = macStart
        self.displays = displays.map { Display(key: $0.key, name: $0.name, frame: $0.frame) }
        self.windows = windows
    }
}

/// Something is saved, but it cannot be read.
public struct Unreadable: Error {
    public init() {}
}

enum SavedFile {
    case none, damaged
    case windows(SavedWindows)

    @MainActor
    init(on mac: any ParkingMac) {
        do {
            guard let data = try mac.readSaved() else {
                self = .none
                return
            }
            self = SavedWindows(data).map(SavedFile.windows) ?? .damaged
        } catch {
            self = .damaged
        }
    }
}

extension CGRect {
    /// Far more than any set of displays needs, and small enough for every conversion.
    fileprivate var isUsable: Bool {
        // `width` would hide a minus sign.
        size.width > 0 && size.height > 0 && [minX, minY, width, height].allSatisfy { abs($0) < 1_000_000 }
    }
}
