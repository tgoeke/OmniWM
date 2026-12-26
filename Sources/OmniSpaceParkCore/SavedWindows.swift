import CoreGraphics
import CryptoKit
import Foundation
import TestAppCore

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
    static let currentVersion = 3
    /// The same without a checksum. It can still be read.
    private static let versionWithoutCheck = 2

    var version = SavedWindows.currentVersion
    var command: Command
    var time: Date
    /// Differs after each start of the Mac. A changed clock does not change it.
    var macStart: String
    var displays: [Display]
    var windows: [Window]
    /// The checksum of everything else, only in the file. One wrong digit can make an open window seem closed, and its
    /// place would be forgotten.
    private var check: String?

    /// The windows of every other command close with it.
    var needsRestoring: Bool { command == .apps }

    /// Whether the windows fit the command. Otherwise the file was changed, and says nothing for certain.
    private var isConsistent: Bool {
        func isOneProgram(_ name: String) -> Bool {
            windows.allSatisfy {
                $0.application == name && $0.pid == windows[0].pid && $0.processStart == windows[0].processStart
            }
        }
        return switch command {
        case .apps: true
        case .own: isOneProgram(Self.ownApplication)
        case .fightsBack: windows.count == 1 && isOneProgram(TestAppKind.fighter.name)
        case .reopens: windows.count == 1 && isOneProgram(TestAppKind.reopener.name)
        }
    }

    /// What the windows of `parktest own` are saved under.
    static let ownApplication = "parktest"

    /// Nil if macOS did not say when it started.
    func isFromBeforeRestart(_ now: String?) -> Bool? {
        guard let now = now.flatMap(UUID.init) else { return nil }
        return UUID(uuidString: macStart) != now
    }

    /// The display that showed most of the window.
    func home(of window: Window) -> Display? {
        displays.max { $0.frame.sharedArea(with: window.frame) < $1.frame.sharedArea(with: window.frame) }
            .flatMap { $0.frame.covers(window.frame) ? $0 : nil }
    }

    func encoded() throws -> Data {
        var checked = self
        checked.version = Self.currentVersion
        checked.check = try checked.checksum()
        return try checked.json()
    }

    /// Of what was understood, so spaces do not matter.
    private func checksum() throws -> String {
        var unchecked = self
        unchecked.check = nil
        return Data(SHA256.hash(data: try unchecked.json())).base64EncodedString()
    }

    private func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Nil for a version that can be read, and if the file is damaged.
    static func otherVersion(in data: Data) -> Int? {
        struct Versioned: Decodable { var version: Int }
        let version = (try? JSONDecoder().decode(Versioned.self, from: data))?.version
        return version.flatMap { $0 < 1 || [currentVersion, versionWithoutCheck].contains($0) ? nil : $0 }
    }

    /// Nil if the file is damaged or has another version.
    init?(_ data: Data) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let saved = try? decoder.decode(SavedWindows.self, from: data),
            [Self.currentVersion, Self.versionWithoutCheck].contains(saved.version), !saved.displays.isEmpty, !saved.windows.isEmpty,
            (saved.displays.map(\.frame) + saved.windows.map(\.frame)).allSatisfy(\.isUsable),
            // As macOS numbers windows. Any other number would stop the program.
            saved.windows.allSatisfy({ CGWindowID(exactly: $0.number).map { $0 > 0 } ?? false }),
            Set(saved.windows.map(\.number)).count == saved.windows.count,
            // Otherwise the window would seem to be closed, and its place would be forgotten.
            // macOS gives no process a higher number, and the last start is in the year 2100.
            saved.windows.allSatisfy({ (1...99_999).contains($0.pid) }),
            saved.windows.allSatisfy({ (1...4_102_444_800_000_000).contains($0.processStart) }),
            // One process has one start.
            Set(saved.windows.map(\.pid)).count == Set(saved.windows.map { [Int($0.pid), $0.processStart] }).count,
            // Any other text would look like a restart of the Mac.
            UUID(uuidString: saved.macStart) != nil, saved.isConsistent,
            saved.version == Self.versionWithoutCheck && saved.check == nil || saved.check != nil && saved.check == (try? saved.checksum())
        else { return nil }
        self = saved
        check = nil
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

/// What came of saving, moving or deleting the saved positions.
public enum SavedChange: Sendable {
    case done, failed
    /// It is not the file that was read or saved last, or that one has changed or gone since. Nothing was done.
    case replaced
}

/// A file with positions that an earlier run could not use. No program changes or deletes it.
public struct SetAsideFile: Equatable, Sendable {
    public let path: String
    /// Nil if it cannot be read.
    public let data: Data?
    /// Listed, but moved or deleted before it could be read.
    public let isGone: Bool
    public init(path: String, data: Data?, isGone: Bool = false) { (self.path, self.data, self.isGone) = (path, data, isGone) }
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
            reason, "parktest leaves the file as it is: \(path)", advice,
            "No test can start before the file is restored or moved to another folder.",
        ]
    }
}

/// What earlier runs of `restore` set aside.
struct EarlierFiles {
    /// Their windows were not returned.
    private(set) var unusable: [String] = []
    /// Nor were these, but an earlier version set aside even a file that it could not read just then.
    private(set) var usable: [String] = []
    /// From before a restart of the Mac, so nothing can return their windows any more.
    private(set) var outdated: [String] = []
    /// Moved or deleted during the look. One can have the name of the current file now.
    private(set) var gone: [String] = []
    /// Why macOS does not list the files.
    private(set) var problem: Unreadable?

    @MainActor
    init(on mac: any ParkingMac) {
        do throws(Unreadable) {
            // What is in a file decides, because its name does not say why it was set aside.
            for file in try mac.setAsideFiles() {
                if file.isGone {
                    gone.append(file.path)
                    continue
                }
                switch file.data.flatMap(SavedWindows.init)?.isFromBeforeRestart(mac.macStart) {
                case true: outdated.append(file.path)
                case false: usable.append(file.path)
                case nil: unusable.append(file.path)
                }
            }
        } catch {
            problem = error
        }
    }

    var areAllReturned: Bool { unusable.isEmpty && usable.isEmpty && gone.isEmpty }

    func lines(savedPath: String, gatherWindows: String) -> [String] {
        var lines: [String] = []
        if !usable.isEmpty {
            lines += ["These saved positions were set aside, so their windows were not returned:"] + usable.map { "  \($0)" }
            lines += [
                "They can still be used. If there is no \((savedPath as NSString).lastPathComponent) in the same folder, give one "
                    + "of them that name, and run parktest restore again.",
            ]
        }
        if !unusable.isEmpty {
            lines += ["These saved positions could not be used, so their windows were not returned:"] + unusable.map { "  \($0)" }
            lines += [
                "Put those windows back by hand. If one is out of reach, run \(gatherWindows)",
                "Then move each of these files to another folder. Until then, restore never ends with 0.",
            ]
        }
        if !gone.isEmpty {
            lines += ["These saved positions were moved or deleted just now, so they could not be looked at:"] + gone.map { "  \($0)" }
            lines += ["Run parktest restore again."]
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
