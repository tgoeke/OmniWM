import Foundation
import OmniparkSettings
import Testing

@testable import OmniparkCore
@testable import OmniparkMac

/// `parktest restore` on a pretend Mac, with real files in a temporary folder.
@MainActor
@Suite final class SavedFileTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID())")
    private var folder: SavedFolder { SavedFolder(path: root.path + "/omnipark") }
    private let place = rect(-2000, 0, 800, 600)

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit {
        chmod(root.path + "/omnipark", 0o700)
        try? FileManager.default.removeItem(at: root)
    }

    /// `parktest` was killed while it hid a window, and its file is in the folder.
    private func crash() throws -> FakeParkingMac {
        let first = FakeParkingMac()
        first.add(1, notes, place)
        var crashed: FakeParkingMac?
        first.at(.seconds(10)) { [first] in crashed = first.afterCrash() }
        _ = try #require(ParkingTest(.apps(nil, putBack: false), on: first, settings: Settings())).run()
        let mac = try #require(crashed)
        #expect(folder.save(try #require(mac.saved)))
        (mac.saved, mac.folder) = (nil, folder)
        return mac
    }

    private func restore(_ mac: FakeParkingMac) -> ParkingReport {
        ParkingRestore(on: mac, settings: SettingsFile(path: "/no/such/file")).run()
    }

    private func confirmNoAdviceToDelete(_ report: ParkingReport) {
        #expect(!report.text.lowercased().contains("delet") && !report.text.lowercased().contains("remove"), "\(report.text)")
    }

    private var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    /// Which file it is, and when it last changed. Works without the right to read it.
    private func identity(_ path: String) -> [Int] {
        var about = stat()
        guard lstat(path, &about) == 0 else { return [] }
        return [
            Int(about.st_ino), Int(about.st_size), Int(about.st_mode), about.st_mtimespec.tv_sec, about.st_mtimespec.tv_nsec,
            about.st_ctimespec.tv_sec, about.st_ctimespec.tv_nsec,
        ]
    }

    private func write(_ text: String, to name: String = "parktest-positions.json") throws {
        try Data(text.utf8).write(to: URL(filePath: folder.path + "/" + name))
    }

    private func savedText() throws -> String { String(decoding: try #require(try folder.read()), as: UTF8.self) }

    private static let tests: [ParkingCommand] = [
        .own(putBack: false), .apps(nil, putBack: false), .fightsBack(putBack: false), .reopens(putBack: false),
    ]

    /// `restore` twice, and then every test. Nothing moves, and the file stays as it is.
    private func confirmTheFileStays(_ mac: FakeParkingMac, _ texts: String...) throws {
        let (before, all) = (identity(folder.file), names)
        #expect(before != [])
        var reasons: [[String]] = []
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 2 && report.lines.contains("No window was moved."), "\(report.text)")
            for text in texts + [folder.file] { #expect(report.text.contains(text), "\(report.text)") }
            confirmNoAdviceToDelete(report)
            #expect(identity(folder.file) == before && names == all)
            reasons.append(report.lines.filter { $0.hasPrefix("The saved positions") || $0.contains(folder.file) })
        }
        #expect(reasons[0] == reasons[1] && reasons[0].count >= 2)
        for command in Self.tests {
            let report = try #require(ParkingTest(command, on: mac, settings: Settings())).run()
            #expect(report.isRefusal && Array(report.lines.prefix(reasons[0].count)) == reasons[0], "\(report.text)")
            confirmNoAdviceToDelete(report)
            #expect(identity(folder.file) == before && names == all)
        }
        #expect(mac.actions.isEmpty)
    }

    // MARK: 1 and 6

    @Test func c1_aFileThatMayNotBeOpenedStays() throws {
        let mac = try crash()
        #expect(chmod(folder.file, 0) == 0)
        try confirmTheFileStays(mac, "this account may not open it")
        // Once it can be read, it still returns the window.
        #expect(chmod(folder.file, 0o600) == 0)
        #expect(restore(mac).status == 0 && mac.frame(of: 1) == place && names == [])
    }

    @Test func c1_aFolderThatMayNotBeOpenedKeepsTheFile() throws {
        let mac = try crash()
        #expect(chmod(folder.path, 0) == 0)
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 2 && report.text.contains("this account may not open it"), "\(report.text)")
        }
        #expect(chmod(folder.path, 0o700) == 0)
        #expect(restore(mac).status == 0 && mac.frame(of: 1) == place)
    }

    /// As if the file belonged to another account, because only an administrator can give one away.
    @Test(arguments: [true, false]) func c1_aFileOfAnotherAccountStays(_ canBeOpened: Bool) throws {
        let mac = try crash()
        if !canBeOpened { #expect(chmod(folder.file, 0) == 0) }
        mac.folder?.account = geteuid() + 1
        try confirmTheFileStays(mac, "it belongs to another account")
    }

    @Test(arguments: ["link", "folder", "large"]) func c1_whatIsNoFileOfParktestStays(_ kind: String) throws {
        let mac = try crash()
        if kind == "large" {
            try write(String(repeating: " ", count: 1_000_001))
        } else {
            let other = root.path + "/other.json"
            try FileManager.default.moveItem(atPath: folder.file, toPath: other)
            if kind == "link" {
                try FileManager.default.createSymbolicLink(atPath: folder.file, withDestinationPath: other)
            } else {
                try FileManager.default.createDirectory(atPath: folder.file, withIntermediateDirectories: false)
            }
        }
        try confirmTheFileStays(mac, kind == "large" ? "it is larger than 1000000 bytes" : "it is not an ordinary file")
    }

    @Test func c1_aFileThatFailsToBeReadJustNowStays() throws {
        let mac = try crash()
        mac.cannotRead = true
        try confirmTheFileStays(mac, "macOS gave error 5")
        mac.cannotRead = false
        #expect(restore(mac).status == 0 && mac.frame(of: 1) == place)
    }

    // MARK: 2 and 6

    @Test(arguments: [1, 3], [true, false]) func c2_aFileFromAnotherVersionStays(_ version: Int, hasOtherParts: Bool) throws {
        let mac = try crash()
        try write(
            hasOtherParts
                ? "{\"version\": \(version), \"places\": [1, 2]}"
                : try savedText().replacing("\"version\" : 2", with: "\"version\" : \(version)"))
        try confirmTheFileStays(mac, "version \(version)", "version 2", "The version of parktest that wrote it can still use it")
    }

    // MARK: 3

    @Test func c3_everyFileThatIsSetAsideHasItsOwnName() throws {
        let mac = try crash()
        let good = try savedText()
        try write("old", to: "parktest-positions-unusable.json")
        mac.macStart = "start 2"
        // The clock of the pretend Mac stands still.
        var all = ["parktest-positions-unusable.json": "old"]
        for text in ["one", good, "", "two", good + "}"] {
            try write(text)
            let report = restore(mac)
            #expect(report.status == 2)
            let new = try #require(Set(names).subtracting(all.keys).first)
            #expect(new.wholeMatch(of: /parktest-positions-unusable-[0-9]{8}T[0-9]{6}\.[0-9]{3}Z\.json/) != nil, "\(new)")
            #expect(report.lines.contains { $0.hasSuffix(folder.path + "/" + new) }, "\(report.text)")
            all[new] = text
            #expect(names == all.keys.sorted())
            for (name, text) in all {
                #expect(try String(contentsOfFile: folder.path + "/" + name, encoding: .utf8) == text)
            }
        }
        #expect(mac.actions.isEmpty)
    }

    // MARK: 4

    @Test func c4_aDamagedFileIsNamedUntilItIsMoved() throws {
        let mac = try crash()
        let half = String(try savedText().prefix(200))
        try write(half)
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("damaged"))
        confirmNoAdviceToDelete(first)
        let path = folder.path + "/" + (try #require(names.first))
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 1 && !report.text.contains("nothing to restore"), "\(report.text)")
            #expect(report.text.contains("their windows were not returned") && report.lines.contains("  " + path))
            confirmNoAdviceToDelete(report)
        }
        #expect(try String(contentsOfFile: path, encoding: .utf8) == half)
        try FileManager.default.moveItem(atPath: path, toPath: root.path + "/moved.json")
        let last = restore(mac)
        #expect(last.status == 0 && last.lines == ["No positions are saved, so there is nothing to restore."])
        #expect(mac.actions.isEmpty)
    }

    @Test func c4_aFileFromBeforeARestartIsOnlyNamed() throws {
        let mac = try crash()
        mac.macStart = "start 2"
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("restarted"))
        confirmNoAdviceToDelete(first)
        let path = folder.path + "/" + (try #require(names.first))
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 0 && report.text.contains("nothing to restore"), "\(report.text)")
            #expect(report.text.contains("restarted") && report.lines.contains("  " + path))
            confirmNoAdviceToDelete(report)
        }
        // Beside a damaged one, each is named for what it is.
        try write("damaged")
        #expect(restore(mac).status == 2)
        let both = restore(mac)
        #expect(both.status == 1 && !both.text.contains("nothing to restore"))
        #expect(names.count == 2 && names.allSatisfy { both.lines.contains("  \(folder.path)/\($0)") }, "\(both.text)")
    }

    /// An earlier version gave every file this name, whatever was wrong with it.
    @Test(arguments: ["damaged", "restart", "same start", "version", "unreadable", "no start"])
    func c4_knowsWhatAnEarlierVersionSetAside(_ kind: String) throws {
        let mac = try crash()
        let old = folder.path + "/parktest-positions-unusable.json"
        try FileManager.default.moveItem(atPath: folder.file, toPath: old)
        switch kind {
        case "damaged": try write("{}", to: "parktest-positions-unusable.json")
        case "restart": mac.macStart = "start 2"
        case "version": try write("{\"version\": 1}", to: "parktest-positions-unusable.json")
        case "unreadable":
            mac.macStart = "start 2"
            #expect(chmod(old, 0) == 0)
        case "no start": mac.macStart = nil
        default: break
        }
        let before = identity(old)
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == (kind == "restart" ? 0 : 1), "\(report.text)")
            #expect(report.lines.contains("  " + old) && identity(old) == before)
            #expect(report.text.contains("nothing to restore") == (kind == "restart"))
            confirmNoAdviceToDelete(report)
        }
        // It does not hold up a test.
        mac.macStart = "start 2"
        #expect(try #require(ParkingTest(.own(putBack: false), on: mac, settings: Settings())).run().status == 0)
        #expect(identity(old) == before)
    }

    @Test func c4_aUsableFileIsRestoredAsBeforeAndNamesTheOther() throws {
        let mac = try crash()
        try write("damaged", to: "parktest-positions-unusable.json")
        let report = restore(mac)
        #expect(report.status == 0 && mac.frame(of: 1) == place)
        #expect(report.lines.contains("  \(folder.path)/parktest-positions-unusable.json"), "\(report.text)")
        #expect(names == ["parktest-positions-unusable.json"])
        #expect(restore(mac).status == 1)
    }

    /// The file of a test that only had windows of its own is deleted, and hides no other.
    @Test(arguments: [true, false]) func c4_theEndOfOwnWindowsHidesNoOtherFile(_ isDamagedLeft: Bool) throws {
        let mac = try crash()
        try write(try savedText().replacing("\"apps\"", with: "\"own\""))
        if isDamagedLeft { try write("damaged", to: "parktest-positions-unusable.json") }
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == (isDamagedLeft ? 1 : 0))
            #expect(report.text.contains("nothing to restore") == !isDamagedLeft, "\(report.text)")
        }
        #expect(names == (isDamagedLeft ? ["parktest-positions-unusable.json"] : []))
    }

    /// The program can look for one file by its name, but macOS does not list the folder.
    @Test func c4_doesNotSayThatNothingIsLeftIfItCannotLook() throws {
        let mac = try crash()
        try FileManager.default.moveItem(atPath: folder.file, toPath: folder.path + "/parktest-positions-unusable.json")
        #expect(chmod(folder.path, 0o300) == 0)
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 2 && !report.text.contains("nothing to restore"), "\(report.text)")
            #expect(report.text.contains(folder.path) && report.text.contains("this account may not open it"))
        }
    }

    // MARK: 5

    @Test(arguments: [true, false]) func c5_aFileThatCannotBeSetAsideStays(_ isDamaged: Bool) throws {
        let mac = try crash()
        if isDamaged { try write("damaged") } else { mac.macStart = "start 2" }
        let before = identity(folder.file)
        #expect(chmod(folder.path, 0o500) == 0)
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 2 && report.text.contains("could not be set aside"))
            #expect(report.text.contains(folder.file) && identity(folder.file) == before)
            confirmNoAdviceToDelete(report)
        }
        #expect(names == ["parktest-positions.json"] && mac.actions.isEmpty)
    }
}
