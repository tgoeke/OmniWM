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

    /// Nil for this version, and if the file is damaged.
    static func otherVersion(in data: Data) -> Int? {
        struct Versioned: Decodable { var version: Int }
        let version = (try? JSONDecoder().decode(Versioned.self, from: data))?.version
        return version == currentVersion ? nil : version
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

/// Something is saved, but it cannot be read. That can be over soon, so it says nothing about what is in it.
public struct Unreadable: Error, Equatable {
    /// Goes on after "because".
    public let reason: String
    public init(reason: String) { self.reason = reason }
}

/// A file with positions that an earlier run could not use. No program changes or deletes it.
public struct SetAsideFile: Equatable, Sendable {
    public let path: String
    /// Nil if it cannot be read.
    public let data: Data?
    public init(path: String, data: Data?) { (self.path, self.data) = (path, data) }
}

enum SavedFile {
    case none, damaged
    /// Both can still be of use, so they stay where they are.
    case unreadable(Unreadable), otherVersion(Int)
    case windows(SavedWindows)

    @MainActor
    init(on mac: any ParkingMac) {
        do throws(Unreadable) {
            guard let data = try mac.readSaved() else {
                self = .none
                return
            }
            if let version = SavedWindows.otherVersion(in: data) {
                self = .otherVersion(version)
            } else {
                self = SavedWindows(data).map(SavedFile.windows) ?? .damaged
            }
        } catch {
            self = .unreadable(error)
        }
    }

    /// Why neither `restore` nor a test goes on, and what to do. Nil if the file does not have to stay.
    func reasonToStay(at path: String) -> [String]? {
        let (reason, advice): (String, String)
        switch self {
        case .none, .damaged, .windows: return nil
        case .unreadable(let error):
            reason = "The saved positions cannot be used, because \(error.reason)."
            advice = "Run parktest restore again once that is corrected."
        case .otherVersion(let version):
            reason = "The saved positions have version \(version), and this parktest uses version \(SavedWindows.currentVersion)."
            advice = "The version of parktest that wrote it can still use it, unless the Mac has restarted since."
        }
        return [
            reason, "The file stays where it is: \(path)", advice,
            "No test can start before the file is restored or moved to another folder.",
        ]
    }
}

/// What earlier runs of `restore` set aside.
struct EarlierFiles {
    /// Their windows were not returned.
    private(set) var unreturned: [String] = []
    /// From before a restart of the Mac, so nothing can return their windows any more.
    private(set) var outdated: [String] = []
    /// Why macOS does not list the files.
    private(set) var problem: Unreadable?

    @MainActor
    init(on mac: any ParkingMac) {
        do throws(Unreadable) {
            let start = mac.macStart
            // What is in a file decides, because its name does not say why it was set aside.
            for file in try mac.setAsideFiles() {
                if let start, let saved = file.data.flatMap(SavedWindows.init), saved.macStart != start {
                    outdated.append(file.path)
                } else {
                    unreturned.append(file.path)
                }
            }
        } catch {
            problem = error
        }
    }

    func lines(savedPath: String, gatherWindows: String) -> [String] {
        var lines: [String] = []
        if !unreturned.isEmpty {
            lines += ["These saved positions could not be used, so their windows were not returned:"] + unreturned.map { "  \($0)" }
            lines += [
                "Put those windows back by hand. If one is out of reach, run \(gatherWindows)",
                "Then move each of these files to another folder. Until then, restore ends with 1 if nothing else is saved.",
            ]
        }
        if !outdated.isEmpty {
            lines += ["The Mac has restarted since these positions were saved, so they fit no open window:"] + outdated.map { "  \($0)" }
        }
        if let problem {
            lines += [
                "It is not known whether positions were set aside earlier, because this folder could not be listed:",
                "  \((savedPath as NSString).deletingLastPathComponent)", "The reason: \(problem.reason).",
            ]
        }
        return lines
    }
}

extension CGRect {
    /// Far more than any set of displays needs, and small enough for every conversion.
    fileprivate var isUsable: Bool {
        // `width` would hide a minus sign.
        size.width > 0 && size.height > 0 && [minX, minY, width, height].allSatisfy { abs($0) < 1_000_000 }
    }
}
