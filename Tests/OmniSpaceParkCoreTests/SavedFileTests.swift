import Foundation
import OmniSpaceParkSettings
import Synchronization
import Testing

@testable import OmniSpaceParkCore
@testable import OmniSpaceParkMac

/// `parktest restore` on a pretend Mac, with real files in a temporary folder.
@MainActor
@Suite final class SavedFileTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
    private lazy var folder = SavedFolder(path: root.path + "/ospark")
    private let place = rect(-2000, 0, 800, 600)

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit {
        chmod(root.path + "/ospark", 0o700)
        try? FileManager.default.removeItem(at: root)
    }

    /// `parktest` was killed while it hid a window, and its file is in the folder.
    private func crash(
        _ command: ParkingCommand = .apps(nil, putBack: false), at time: Duration = .seconds(10)
    ) throws -> FakeParkingMac {
        let first = FakeParkingMac()
        first.add(1, notes, place)
        var crashed: FakeParkingMac?
        first.at(time) { [first] in crashed = first.afterCrash() }
        _ = try #require(ParkingTest(command, on: first, settings: Settings())).run()
        let mac = try #require(crashed)
        #expect(folder.save(try #require(mac.saved)) == .done)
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

    /// As an earlier version wrote it, so that the other rules are tested.
    private func oldText() throws -> String { try withoutCheck(try #require(try folder.read())) }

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
        mac.folder = SavedFolder(path: folder.path, account: geteuid() + 1)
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

    @Test(arguments: [1, 4], [true, false]) func c2_aFileFromAnotherVersionStays(_ version: Int, hasOtherParts: Bool) throws {
        let mac = try crash()
        try write(
            hasOtherParts
                ? "{\"version\": \(version), \"places\": [1, 2]}"
                : try savedText().replacing("\"version\" : 3", with: "\"version\" : \(version)"))
        try confirmTheFileStays(mac, "version \(version)", "version 3", "The version of parktest that wrote it can still use it")
    }

    // MARK: 3

    @Test func c3_everyFileThatIsSetAsideHasItsOwnName() throws {
        let mac = try crash()
        let good = try savedText()
        try write("old", to: "parktest-positions-unusable.json")
        mac.macStart = FakeParkingMac.nextStart
        // The clock of the pretend Mac stands still.
        var all = ["parktest-positions-unusable.json": "old"]
        for text in ["one", good, "", "two", good + "}"] {
            try write(text)
            let report = restore(mac)
            #expect(report.status == 2)
            let new = try #require(Set(names).subtracting(all.keys).first)
            #expect(new.wholeMatch(of: /parktest-positions-unusable-[0-9]{8}T[0-9]{6}\.[0-9]{3}Z(_[0-9]+)?\.json/) != nil, "\(new)")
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
        mac.macStart = FakeParkingMac.nextStart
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
        case "restart": mac.macStart = FakeParkingMac.nextStart
        case "version": try write("{\"version\": 1}", to: "parktest-positions-unusable.json")
        case "unreadable":
            mac.macStart = FakeParkingMac.nextStart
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
            #expect(report.text.contains("They can still be used") == (kind == "same start"))
            confirmNoAdviceToDelete(report)
        }
        // It does not hold up a test.
        mac.macStart = FakeParkingMac.nextStart
        #expect(try #require(ParkingTest(.own(putBack: false), on: mac, settings: Settings())).run().status == 0)
        #expect(identity(old) == before)
    }

    /// As the output says.
    @Test func c4_aFileThatCanStillBeUsedReturnsTheWindow() throws {
        let mac = try crash()
        let old = folder.path + "/parktest-positions-unusable.json"
        try FileManager.default.moveItem(atPath: folder.file, toPath: old)
        #expect(restore(mac).text.contains("If there is no parktest-positions.json in the same folder, give one of them that name"))
        try FileManager.default.moveItem(atPath: old, toPath: folder.file)
        #expect(restore(mac).status == 0 && mac.frame(of: 1) == place && names == [])
    }

    @Test func c4_aUsableFileIsRestoredAsBeforeAndNamesTheOther() throws {
        let mac = try crash()
        try write("damaged", to: "parktest-positions-unusable.json")
        let report = restore(mac)
        #expect(report.status == 1 && mac.frame(of: 1) == place)
        #expect(report.lines.contains("  \(folder.path)/parktest-positions-unusable.json"), "\(report.text)")
        #expect(report.text.contains("Until then, restore never ends with 0."))
        #expect(names == ["parktest-positions-unusable.json"])
        #expect(restore(mac).status == 1)
    }

    /// The owner gives the second file the name of the current one, as the output says, while the first one is read.
    @Test func c4_aFileThatIsRenamedDuringTheLookIsNotForgotten() throws {
        let mac = try crash()
        let (path, prefix) = (folder.file, folder.path + "/parktest-positions-unusable")
        let usable = prefix + "-20270115T080000.000Z.json"
        try FileManager.default.moveItem(atPath: path, toPath: usable)
        var old = try #require(SavedWindows(try Data(contentsOf: URL(filePath: usable))))
        old.macStart = FakeParkingMac.nextStart
        try old.encoded().write(to: URL(filePath: prefix + "-20260115T080000.000Z.json"))
        let looks = Mutex(0)
        mac.folder = SavedFolder(path: folder.path) { moment in
            guard moment == .beforeOpening else { return }
            // The first look is for the current file.
            if looks.withLock({ $0 += 1; return $0 == 2 }) { rename(usable, path) }
        }
        let first = restore(mac)
        #expect(first.status == 1 && first.lines.contains("  " + usable) && first.lines.contains("Run parktest restore again."), "\(first.text)")
        #expect(!first.text.contains("nothing to restore") && mac.actions.isEmpty)
        #expect(restore(mac).status == 0 && mac.frame(of: 1) == place)
    }

    /// The current file is for another window than the one that was set aside. Only a restart makes that one useless.
    @Test(arguments: [true, false]) func c4_endsWithZeroOnlyIfNoOtherFileIsOfUse(_ isFromBeforeRestart: Bool) throws {
        let mac = try crash()
        let (current, hidden) = (try #require(try folder.read()), mac.frame(of: 1))
        let old = folder.path + "/parktest-positions-unusable.json"
        try FileManager.default.moveItem(atPath: folder.file, toPath: old)
        var saved = try #require(SavedWindows(current))
        saved.windows[0].number = 2
        if isFromBeforeRestart {
            mac.macStart = FakeParkingMac.nextStart
            saved.macStart = FakeParkingMac.nextStart
        }
        try saved.encoded().write(to: URL(filePath: folder.file))
        mac.add(2, notes, rect(10, 40, 800, 600))
        let first = restore(mac)
        #expect(mac.frame(of: 2) == place && mac.frame(of: 1) == hidden && names == ["parktest-positions-unusable.json"])
        #expect(first.status == (isFromBeforeRestart ? 0 : 1) && first.lines.contains("  " + old), "\(first.text)")
        // Nothing has changed, so the next run says the same.
        #expect(restore(mac).status == first.status)
    }

    private nonisolated static let ownTests: [ParkingCommand] = [.own(putBack: false), .fightsBack(putBack: false), .reopens(putBack: false)]

    /// The file of a test that only had windows of its own is deleted, and hides no other.
    @Test(arguments: ownTests, [true, false])
    func c4_theEndOfOwnWindowsHidesNoOtherFile(_ command: ParkingCommand, isDamagedLeft: Bool) throws {
        let mac = try crash(command, at: .seconds(3))
        if isDamagedLeft { try write("damaged", to: "parktest-positions-unusable.json") }
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == (isDamagedLeft ? 1 : 0))
            #expect(report.text.contains("nothing to restore") == !isDamagedLeft, "\(report.text)")
        }
        #expect(names == (isDamagedLeft ? ["parktest-positions-unusable.json"] : []))
    }

    @Test(arguments: ownTests) func c3_ownWindowsFromBeforeARestartAreSetAside(_ command: ParkingCommand) throws {
        let mac = try crash(command, at: .seconds(3))
        let text = try savedText()
        mac.macStart = FakeParkingMac.nextStart
        let test = try #require(ParkingTest(command, on: mac, settings: Settings())).run()
        #expect(test.isRefusal && test.lines[0] == String.savedBeforeRestart + " Run parktest restore first.", "\(test.text)")
        #expect(try savedText() == text)
        #expect(restore(mac).status == 2 && names.count == 1)
        #expect(try String(contentsOfFile: folder.path + "/" + (try #require(names.first)), encoding: .utf8) == text)
        #expect(restore(mac).status == 0)
    }

    /// The window is still hidden, and only the command in the file has changed.
    @Test(arguments: ["own", "fights-back", "reopens"]) func c4_aChangedCommandIsDamage(_ command: String) throws {
        let mac = try crash()
        let text = try oldText().replacing("\"apps\"", with: "\"\(command)\"")
        try write(text)
        let test = try #require(ParkingTest(.own(putBack: false), on: mac, settings: Settings())).run()
        #expect(test.isRefusal && test.lines[0].contains("damaged") && names == ["parktest-positions.json"])
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("damaged"), "\(first.text)")
        #expect(try String(contentsOfFile: folder.path + "/" + (try #require(names.first)), encoding: .utf8) == text)
        #expect(restore(mac).status == 1 && restore(mac).status == 1)
    }

    /// Nobody can tell whether it is hidden, so its place stays saved.
    @Test func c4_keepsOwnWindowsThatMayBeOpen() throws {
        let mac = try crash(.own(putBack: false), at: .seconds(3))
        mac.add(500, app(mac.pid, "parktest"), place)
        let before = identity(folder.file)
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 2 && report.text.contains("may still be open"), "\(report.text)")
            confirmNoAdviceToDelete(report)
            #expect(try #require(ParkingTest(.own(putBack: false), on: mac, settings: Settings())).run().isRefusal)
            #expect(identity(folder.file) == before)
        }
        mac.windowsByNumber[500] = nil
        #expect(restore(mac).status == 0 && names == [])
    }

    /// Otherwise it would look like a restart, which needs no more attention.
    @Test(arguments: ["", "x", "6F6B3A52"]) func c4_aDamagedStartOfTheMacIsNoRestart(_ start: String) throws {
        let mac = try crash()
        try write(try oldText().replacing(FakeParkingMac.start, with: start))
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("damaged"), "\(first.text)")
        for _ in 1...2 { #expect(restore(mac).status == 1) }
    }

    /// Otherwise the window would seem to be closed, and its place would be forgotten.
    @Test(arguments: ["pid", "processStart"], ["-1", "0", "9000000000000000000"])
    func c4_anImpossibleProcessIsDamage(_ key: String, _ value: String) throws {
        let mac = try crash()
        let text = try oldText()
        let old = "\"\(key)\" : \(key == "pid" ? "1" : "1001")"
        try #require(text.contains(old))
        try write(text.replacing(old, with: "\"\(key)\" : \(value)"))
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("damaged") && names.count == 1, "\(first.text)")
        for _ in 1...2 { #expect(restore(mac).status == 1 && names.count == 1) }
    }

    /// Each result is possible, so only the checksum shows it. Without it, the window would seem to be closed or would go
    /// to a wrong place, and its place would be forgotten.
    @Test(arguments: [
        ("\"processStart\" : 1001", "\"processStart\" : 1002"), ("\"pid\" : 1,", "\"pid\" : 7,"), ("\"number\" : 1,", "\"number\" : 7,"),
        ("800", "801"), ("\"key 4\"", "\"key 5\""), ("\"Notes\"", "\"Private budget\""), ("\"check\" : \"", "\"check\" : \"A"),
        ("\"check\"", "\"Check\""), ("\"check\" : \"", "\"check\" : null, \"other\" : \""), ("\"version\" : 3", "\"version\" : 2"),
    ])
    func c4_aPlausibleChangeIsDamage(_ old: String, _ new: String) throws {
        let mac = try crash()
        let (text, hidden) = (try savedText(), mac.frame(of: 1))
        try #require(text.contains(old))
        let changed = text.replacing(old, with: new)
        try write(changed)
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("damaged") && names.count == 1, "\(first.text)")
        #expect(try String(contentsOfFile: folder.path + "/" + (try #require(names.first)), encoding: .utf8) == changed)
        let second = restore(mac)
        #expect(second.status == 1 && mac.actions.isEmpty && mac.frame(of: 1) == hidden)
        // What somebody wrote into it is not repeated.
        #expect(!(first.lines + second.lines + mac.messages).joined().contains("Private"))
    }

    @Test func c4_aFileWithoutAChecksumStillReturnsTheWindow() throws {
        let mac = try crash()
        try write(try oldText())
        #expect(restore(mac).status == 0 && mac.frame(of: 1) == place && names == [])
    }

    /// The second window would seem to be closed, although both are hidden.
    @Test func c4_twoStartsOfOneProcessAreDamage() throws {
        let mac = try crash()
        var saved = try #require(SavedWindows(Data(try savedText().utf8)))
        var second = saved.windows[0]
        second.number = 2
        saved.windows.append(second)
        #expect(SavedWindows(try saved.encoded()) == saved)
        saved.windows[1].processStart += 1
        let data = try saved.encoded()
        try data.write(to: URL(filePath: folder.file))
        mac.add(2, notes, place)
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("damaged") && mac.actions.isEmpty, "\(first.text)")
        #expect(try Data(contentsOf: URL(filePath: folder.path + "/" + (try #require(names.first)))) == data)
        for _ in 1...2 { #expect(restore(mac).status == 1 && names.count == 1) }
    }

    @Test(arguments: [0, -1]) func c4_noVersionBelowOneExists(_ version: Int) throws {
        let mac = try crash()
        try write("{\"version\": \(version)}")
        let first = restore(mac)
        #expect(first.status == 2 && first.lines[0].contains("damaged"), "\(first.text)")
        #expect(restore(mac).status == 1)
    }

    @Test func c4_aRunningTestKeepsItsFile() throws {
        let mac = try crash()
        try write("damaged")
        let before = identity(folder.file)
        mac.lockResult = .busy
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 2 && report.lines[0].contains("Another parktest is running"), "\(report.text)")
            #expect(identity(folder.file) == before && names == ["parktest-positions.json"])
        }
    }

    /// Even if everything else went well, nobody knows whether a file is left.
    @Test func c4_showsInTheStatusThatItCouldNotLook() throws {
        let mac = try crash()
        mac.cannotList = true
        let report = restore(mac)
        #expect(report.status == 1 && mac.frame(of: 1) == place && names == [], "\(report.text)")
        #expect(report.text.contains("could not be listed"))
    }

    /// The same with the real right: the file can be opened by its name.
    @Test func c4_restoresFromAFolderThatItCannotList() throws {
        let mac = try crash()
        #expect(chmod(folder.path, 0o300) == 0)
        let report = restore(mac)
        #expect(report.status == 1 && mac.frame(of: 1) == place, "\(report.text)")
        #expect(report.text.contains("could not be listed") && report.text.contains("this account may not open it"))
        #expect(chmod(folder.path, 0o700) == 0 && names == [])
    }

    // MARK: Another file comes meanwhile

    /// It happens while `restore` waits for the displays. With `isLeft`, the window does not return, so its place would
    /// be saved again.
    @Test(arguments: ["new", "changed", "closed to all"], [true, false])
    func c5_leavesAnotherOrChangedFileAsItIs(_ kind: String, isLeft: Bool) throws {
        let mac = try crash()
        if isLeft { mac.ignoresMoves = [1] }
        let path = folder.file
        var before: [Int] = []
        mac.after(.seconds(1)) { [self] in
            switch kind {
            case "closed to all": chmod(path, 0)
            case "new":
                unlink(path)
                fallthrough
            default: try? Data("another".utf8).write(to: URL(filePath: path))
            }
            before = identity(path)
        }
        let report = restore(mac)
        #expect(report.status == 1 && report.lines.contains(.savedReplaced(path)), "\(report.text)")
        #expect(!report.text.contains("Still saved"))
        confirmNoAdviceToDelete(report)
        #expect(before != [] && identity(path) == before && names == ["parktest-positions.json"])
    }

    /// The owner moves the file away while `restore` waits. It is not written again, and its end is not taken for success.
    @Test(arguments: [true, false]) func c5_aFileThatIsMovedAwayIsNotWrittenAgain(isLeft: Bool) throws {
        let mac = try crash()
        if isLeft { mac.ignoresMoves = [1] }
        let (path, moved) = (folder.file, root.path + "/moved.json")
        mac.after(.seconds(1)) { rename(path, moved) }
        let report = restore(mac)
        #expect(report.status == 1 && report.lines.contains(.savedReplaced(path)) && !report.text.contains("Still saved"), "\(report.text)")
        #expect(names == [] && FileManager.default.fileExists(atPath: moved))
        // It was moved on purpose, so the next one starts anew.
        #expect(restore(mac).status == 0)
    }

    /// Between the look at the folder and the opening of the file. Nothing was restored, so it is no success.
    @Test func c5_aFileThatVanishesBeforeItIsOpenedIsNoSuccess() throws {
        let mac = try crash()
        let (path, moved) = (folder.file, root.path + "/moved.json")
        mac.folder = SavedFolder(path: folder.path) { if $0 == .beforeOpening { rename(path, moved) } }
        let report = restore(mac)
        #expect(report.status == 2 && report.text.contains("it was moved or deleted just now"), "\(report.text)")
        #expect(!report.text.contains("nothing to restore") && mac.actions.isEmpty)
    }

    /// Another program sets it aside between the two looks of `restore`.
    @Test(arguments: [true, false]) func c4_seesAFileThatIsSetAsideMeanwhile(_ isDamaged: Bool) throws {
        let mac = try crash()
        if isDamaged { try write("damaged") }
        let (path, aside) = (folder.file, folder.path + "/parktest-positions-unusable.json")
        mac.ignoresMoves = [1]
        mac.afterFirstLook = { rename(path, aside) }
        let report = restore(mac)
        #expect(report.status != 0 && !report.text.contains("nothing to restore"), "\(report.text)")
        #expect(report.lines.contains("  " + aside) && names.contains("parktest-positions-unusable.json"))
    }

    /// The files behind the link can be a copy.
    @Test(arguments: ["there", "missing", "missing above"]) func c1_neverWorksThroughALink(_ kind: String) throws {
        let mac = try crash()
        let other = root.path + "/other"
        try FileManager.default.moveItem(atPath: folder.path, toPath: other)
        let before = identity(other + "/parktest-positions.json")
        var target = other
        if kind == "missing" { target = root.path + "/none" }
        if kind == "missing above" {
            let above = root.path + "/above"
            try FileManager.default.createSymbolicLink(atPath: above, withDestinationPath: root.path + "/none")
            mac.folder = SavedFolder(path: above + "/ospark")
        } else {
            try FileManager.default.createSymbolicLink(atPath: folder.path, withDestinationPath: target)
        }
        for _ in 1...2 {
            let report = restore(mac)
            #expect(report.status == 2 && !report.text.contains("nothing to restore") && report.text.contains("link"), "\(report.text)")
            #expect(try #require(ParkingTest(.own(putBack: false), on: mac, settings: Settings())).run().isRefusal)
        }
        #expect(identity(other + "/parktest-positions.json") == before && mac.actions.isEmpty)
        // For the cleanup.
        if kind != "missing above" { unlink(folder.path) }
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
        if isDamaged { try write("damaged") } else { mac.macStart = FakeParkingMac.nextStart }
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

/// A saved file as version 2, which had no checksum.
func withoutCheck(_ data: Data) throws -> String {
    let text = String(decoding: data, as: UTF8.self)
    let line = try #require(text.firstMatch(of: /\ *"check" : "[^"]*",\n/))
    return text.replacingCharacters(in: line.range, with: "").replacing("\"version\" : 3", with: "\"version\" : 2")
}
