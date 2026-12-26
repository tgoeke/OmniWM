import ApplicationServices
import CVirtualDisplay
import Dispatch
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Synchronization
import TestAppCore
import Testing

@testable import OmniSpaceParkMac

/// None of these creates a display.
@Suite struct OmniSpaceParkMacTests {
    @Test func thisMacOSHasThePrivateParts() {
        #expect(CVirtualDisplayMissingParts() == [])
        #expect(canNumberAccessibilityWindows)
        #expect(OpenWindows() != nil)
    }

    @Test func onlyOneErrorMeansThatTheTerminalMayNotAsk() {
        #expect(NoAnswer(.apiDisabled).isForbidden)
        for error in [AXError.cannotComplete, .failure, .invalidUIElement] { #expect(!NoAnswer(error).isForbidden) }
    }

    @Test func aLockIsHeldOnceAndFreedWithItsFile() async throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID()).lock").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        // The file alone, as a crash leaves it, does not count.
        let other = open(path, O_CREAT | O_RDWR, 0o600)
        #expect(flock(other, LOCK_EX | LOCK_NB) == 0)
        #expect(FileLock(path: path).result == .busy)
        close(other)
        // A program that another test starts at this moment shares the file until it runs.
        #expect(try await wait { FileLock(path: path).result == .taken })
        #expect(FileLock(path: path).result == .busy)
        #expect(FileLock(path: "/no/such/folder/lock").result == .failed)
    }

    @Test func aSignalAsksToStopOnce() {
        let stop = StopRequest()
        let notified = DispatchSemaphore(value: 0)
        let sources = stop.listen(to: [SIGUSR1]) { notified.signal() }
        #expect(!stop.wasMade)
        kill(getpid(), SIGUSR1)
        #expect(notified.wait(timeout: .now() + 5) == .success)
        #expect(stop.wasMade)
        #expect(!stop.make())
        for source in sources { source.cancel() }
    }

    /// A pipe that is full, because its reader does not read, must not hold up the return of the windows.
    @Test func outputThatNobodyReadsHoldsUpNothing() throws {
        let pipe = Pipe()
        let (reader, writer) = (pipe.fileHandleForReading, pipe.fileHandleForWriting)
        let long = String(repeating: "x", count: 200_000)
        let start = ContinuousClock.now
        sayLater(long, to: writer.fileDescriptor)
        sayLater("second", to: writer.fileDescriptor)
        #expect(ContinuousClock.now - start < .seconds(2))
        // The result waits for a reader and comes last.
        let isPrinted = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            sayLast("result", to: writer.fileDescriptor)
            try? writer.close()
            isPrinted.signal()
        }
        #expect(isPrinted.wait(timeout: .now() + 0.1) == .timedOut)
        #expect(try reader.readToEnd() == Data((long + "\nsecond\nresult\n").utf8))
        #expect(isPrinted.wait(timeout: .now() + 5) == .success)
    }

    /// In a file of its own, not in the preferences of this account.
    @Test func forgetsThePositionAndNothingElse() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID()).plist")
        defer { try? FileManager.default.removeItem(at: file) }
        let saved: NSDictionary = [TestAppKind.savedFrameKey: "1 2 3 4", "AppleLanguages": ["nl"]]
        try saved.write(to: file)
        let domain = file.deletingPathExtension().path
        #expect(forgetPreference(TestAppKind.savedFrameKey, of: domain))
        #expect(NSDictionary(contentsOf: file) == ["AppleLanguages": ["nl"]])
        #expect(forgetPreference(TestAppKind.savedFrameKey, of: domain))
    }

    /// Ctrl-C, an ordinary `kill` and a closed terminal window.
    @Test func theUsualSignalsAskToStop() throws {
        for number in [SIGINT, SIGTERM, SIGHUP] {
            try #require(StopRequest.signals.contains(number))
            let stop = StopRequest()
            let notified = DispatchSemaphore(value: 0)
            let sources = stop.listen { notified.signal() }
            // The default action is not restored. A signal on its way would end the test process.
            defer { for source in sources { source.cancel() } }
            kill(getpid(), number)
            #expect(notified.wait(timeout: .now() + 5) == .success)
            #expect(stop.wasMade)
        }
    }

    // MARK: Starting a test application, tried with small programs without a window

    private func start(_ script: String, _ settings: Settings = Settings()) throws -> TestAppProcess {
        try TestAppProcess(URL(filePath: "/bin/sh"), ["-c", script], settings: settings)
    }

    private func wait(until isDone: () -> Bool) async throws -> Bool {
        for _ in 0..<250 {
            if isDone() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    @Test func readsWhatAProgramPrintsWhileItRuns() async throws {
        let program = try start("echo one; echo two >&2; exec sleep 30")
        defer { program.kill() }
        #expect(try await wait { program.status.output == "one\n" })
        #expect(program.status.end == nil)
        // Ctrl-C in the terminal must reach only this program, so that it can clean up in order.
        #expect(getpgid(program.status.pid) != getpgrp())
    }

    @Test func aTestApplicationGetsTheSettings() async throws {
        let settings = try Settings(json: Data(#"{ "testApps.equalLooks": 7 }"#.utf8))
        let program = try start("echo \"$OSPARK_SETTINGS\"", settings)
        #expect(try await wait { program.status.output == "{\"testApps.equalLooks\":7}\n" })
    }

    @Test func tellsANormalEndFromAnother() async throws {
        for (script, end) in [("exit 0", true), ("exit 3", false), ("kill -SEGV $$", false)] {
            let program = try start(script)
            #expect(try await wait { program.status.end != nil })
            #expect((program.status.end == .normal) == end)
        }
        #expect(throws: (any Error).self) { try TestAppProcess(URL(filePath: "/no/such/program"), [], settings: Settings()) }
    }

    @Test func killsAProgramThatIgnoresRequests() async throws {
        let program = try start("trap '' TERM INT; echo ready; while :; do sleep 0.05; done")
        #expect(try await wait { program.status.output == "ready\n" })
        program.kill()
        #expect(try await wait { program.status.end == .other })
    }

    @Test func findsTheTestApplicationsInTheBuildFolder() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let command = root.appending(path: ".build/out/Products/Release/parktest")
        #expect(TestAppProcess.program(.fighter, for: command) == nil)
        let folder = root.appending(path: ".build/test-apps/Ospark Test Fighter.app/Contents/MacOS")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appending(path: "ospark-test-fighter")
        #expect(FileManager.default.createFile(
            atPath: program.path, contents: nil, attributes: [.posixPermissions: 0o700]))
        #expect(TestAppProcess.program(.fighter, for: command)?.lastPathComponent == "ospark-test-fighter")
        #expect(TestAppProcess.program(.reopener, for: command) == nil)
        #expect(TestAppProcess.program(.fighter, for: root.appending(path: "bin/parktest")) == nil)
    }
}

/// Everything is written to a temporary folder.
@Suite final class SavedFolderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
    private lazy var folder = SavedFolder(path: root.path + "/ospark")

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func mode(_ path: String) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    }

    private var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    @Test func c4_savesReplacesAndDeletes() throws {
        #expect(try folder.read() == nil)
        #expect(folder.save(Data("one".utf8)) == .done)
        let large = Data(repeating: 7, count: 300_000)
        #expect(folder.save(large) == .done)
        #expect(try folder.read() == large)
        #expect(names == ["parktest-positions.json"])
        #expect(folder.delete() == .done && folder.delete() == .done)
        #expect(try folder.read() == nil && names == [])
    }

    @Test func c5_onlyTheOwnerCanReadIt() throws {
        // As if somebody had opened the folder.
        try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: false)
        #expect(chmod(folder.path, 0o777) == 0)
        #expect(folder.save(Data("one".utf8)) == .done)
        #expect(try mode(folder.path) == 0o700 && mode(folder.file) == 0o600)
        #expect(names == ["parktest-positions.json"])
    }

    /// The folder above it is shared with the app and its other tools.
    @Test(arguments: [true, false]) func makesTheSharedFolderButNeverChangesIt(isThere: Bool) throws {
        let shared = root.path + "/omnispacewm"
        if isThere {
            try FileManager.default.createDirectory(atPath: shared, withIntermediateDirectories: false)
            try Data("other".utf8).write(to: URL(filePath: shared + "/parktest-positions.json"))
            #expect(chmod(shared, 0o755) == 0)
        }
        let folder = SavedFolder(path: shared + "/ospark")
        #expect(try folder.read() == nil)
        #expect(folder.save(Data("one".utf8)) == .done)
        #expect(try mode(shared) == (isThere ? 0o755 : 0o700) && mode(folder.path) == 0o700)
        #expect(folder.delete() == .done)
        #expect(try FileManager.default.contentsOfDirectory(atPath: shared).sorted() == ["ospark"] + (isThere ? ["parktest-positions.json"] : []))
    }

    @Test func c4_aFailedSaveKeepsTheEarlierFile() throws {
        #expect(folder.save(Data("one".utf8)) == .done)
        // Nothing may replace a locked file.
        #expect(chflags(folder.file, UInt32(UF_IMMUTABLE)) == 0)
        #expect(try folder.read() == Data("one".utf8))
        #expect(folder.save(Data("two".utf8)) == .failed)
        #expect(try folder.read() == Data("one".utf8) && names == ["parktest-positions.json"])
        #expect(chflags(folder.file, 0) == 0)
        #expect(SavedFolder(path: root.path + "/no/such/folder").save(Data()) == .failed)
    }

    @Test func c5_followsNoLink() throws {
        let other = root.appending(path: "other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(atPath: folder.path, withDestinationPath: other.path)
        #expect(folder.save(Data("one".utf8)) == .failed)
        try FileManager.default.removeItem(atPath: folder.path)
        try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: false)
        try Data("other".utf8).write(to: other.appending(path: "file"))
        try FileManager.default.createSymbolicLink(
            atPath: folder.file, withDestinationPath: other.appending(path: "file").path)
        #expect(throws: Unreadable.self) { try folder.read() }
        #expect(folder.save(Data("two".utf8)) == .replaced && folder.delete() == .replaced && folder.setAside(at: Date()).change == .replaced)
        #expect(names == ["parktest-positions.json"])
        #expect(try Data(contentsOf: other.appending(path: "file")) == Data("other".utf8))
    }

    /// `parktest` has saved one, and then somebody puts another one there, changes it or closes it.
    @Test(arguments: ["new", "changed", "same length and time", "closed to all"])
    func c5_leavesAFileThatItDidNotRead(_ kind: String) throws {
        #expect(folder.save(Data("one".utf8)) == .done)
        let url = URL(filePath: folder.file)
        let time = try FileManager.default.attributesOfItem(atPath: folder.file)[.modificationDate]
        switch kind {
        case "new": try Data("two".utf8).write(to: url, options: .atomic)
        case "changed": try Data("another".utf8).write(to: url)
        case "closed to all": #expect(chmod(folder.file, 0) == 0)
        default:
            try Data("two".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: try #require(time)], ofItemAtPath: folder.file)
        }
        // Reading it back is no permission to delete it.
        #expect(folder.contains(Data("two".utf8)) == ["new", "same length and time"].contains(kind))
        #expect(folder.save(Data("three".utf8)) == .replaced && folder.delete() == .replaced)
        #expect(folder.setAside(at: Date()) == (.replaced, folder.file) && names == ["parktest-positions.json"])
        #expect(chmod(folder.file, 0o600) == 0)
        let text = ["changed": "another", "closed to all": "one"][kind] ?? "two"
        #expect(try Data(contentsOf: url) == Data(text.utf8))
    }

    /// Another program does something once, at a moment that no test could hit otherwise.
    private func folder(at moment: SavedFolder.Moment, count: Int = 1, _ act: @escaping @Sendable () -> Void) -> SavedFolder {
        let left = Mutex(count)
        return SavedFolder(path: folder.path) { now in
            guard now == moment else { return }
            let isTime = left.withLock { $0 -= 1; return $0 == 0 }
            if isTime { act() }
        }
    }

    @Test func c5_neverUsesTheNameOfAnotherFile() throws {
        #expect(folder.save(Data("one".utf8)) == .done)
        try FileManager.default.moveItem(atPath: folder.file, toPath: folder.file + ".new")
        #expect(folder.save(Data("two".utf8)) == .replaced && folder.delete() == .replaced)
        #expect(names == ["parktest-positions.json.new"])
        #expect(try Data(contentsOf: URL(filePath: folder.file + ".new")) == Data("one".utf8))
    }

    @Test(arguments: [SavedFolder.Moment.beforeCheck, .afterCheck]) func c5_aFirstSaveReplacesNothing(_ moment: SavedFolder.Moment) throws {
        let path = folder.file
        let folder = folder(at: moment) { try? Data("other".utf8).write(to: URL(filePath: path)) }
        #expect(folder.save(Data("one".utf8)) == .replaced)
        #expect(try Data(contentsOf: URL(filePath: path)) == Data("other".utf8) && names == ["parktest-positions.json"])
    }

    @Test(arguments: [SavedFolder.Moment.beforeCheck, .afterCheck], [true, false])
    func c5_aFileThatVanishesInTheLastMomentIsNoSuccess(_ moment: SavedFolder.Moment, isSetAside: Bool) throws {
        #expect(self.folder.save(Data("one".utf8)) == .done)
        let (path, moved) = (self.folder.file, root.path + "/moved")
        let folder = folder(at: moment) { rename(path, moved) }
        #expect(try folder.read() != nil)
        #expect((isSetAside ? folder.setAside(at: Date()).change : folder.delete()) == .replaced)
        #expect(names == [] && FileManager.default.fileExists(atPath: moved))
    }

    /// The first name is taken. Before the second try, a good file is there.
    @Test func c3_setsNoOtherFileAsideAfterACollision() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(self.folder.save(Data("damaged".utf8)) == .done)
        let taken = "parktest-positions-unusable-20270115T080000.000Z.json"
        try Data("old".utf8).write(to: URL(filePath: self.folder.path + "/" + taken))
        let path = self.folder.file
        let folder = folder(at: .beforeCheck, count: 2) { try? Data("good".utf8).write(to: URL(filePath: path), options: .atomic) }
        #expect(try folder.read() != nil)
        #expect(folder.setAside(at: date).change == .replaced)
        #expect(names == [taken, "parktest-positions.json"].sorted())
        #expect(try Data(contentsOf: URL(filePath: path)) == Data("good".utf8))
    }

    @Test func c5_noticesThatItsFileIsGone() throws {
        #expect(folder.save(Data("one".utf8)) == .done)
        try FileManager.default.moveItem(atPath: folder.file, toPath: root.path + "/moved")
        #expect(folder.save(Data("two".utf8)) == .replaced && folder.delete() == .replaced && folder.setAside(at: Date()).change == .replaced)
        #expect(names == [])
        // Once it has seen that there is none, it can save again.
        #expect(try folder.read() == nil && folder.save(Data("two".utf8)) == .done && folder.delete() == .done)
    }

    @Test func c5_savesNothingOverAFileThatItNeverRead() throws {
        #expect(folder.save(Data("one".utf8)) == .done)
        let other = SavedFolder(path: folder.path)
        #expect(other.save(Data("two".utf8)) == .replaced && other.delete() == .replaced && other.setAside(at: Date()).change == .replaced)
        #expect(try other.read() == Data("one".utf8) && names == ["parktest-positions.json"])
        #expect(other.delete() == .done && names == [])
    }

    @Test func c9_setsAFileAside() throws {
        for text in ["one", "two"] {
            #expect(folder.save(Data(text.utf8)) == .done)
            let (change, aside) = folder.setAside(at: Date())
            #expect(change == .done)
            #expect(try Data(contentsOf: URL(filePath: aside)) == Data(text.utf8))
            #expect(try folder.read() == nil && mode(aside) == 0o600)
        }
        #expect(folder.setAside(at: Date()).change == .failed)
    }

    @Test func c3_theNamesSortByTime() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var paths: [String] = []
        for seconds in [0, 0, 0, 1, 1, 60, 86_400, 40_000_000] {
            #expect(folder.save(Data("x".utf8)) == .done)
            paths.append(folder.setAside(at: start + TimeInterval(seconds)).path)
        }
        #expect(paths == paths.sorted() && Set(paths).count == paths.count)
        #expect(paths[0].hasSuffix("/parktest-positions-unusable-20270115T080000.000Z.json"))
        #expect(try folder.setAsideFiles().map(\.path) == paths)
    }

    /// More than there are milliseconds in a second.
    @Test func c3_findsANameHoweverManyAreTaken() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(folder.save(Data("new".utf8)) == .done)
        for count in 1...1100 {
            let name = "parktest-positions-unusable-20270115T080000.000Z\(count > 1 ? "_\(count)" : "").json"
            try Data("old".utf8).write(to: URL(filePath: folder.path + "/" + name))
        }
        let path = folder.setAside(at: date).path
        #expect(path.hasSuffix("/parktest-positions-unusable-20270115T080000.000Z_1101.json"))
        let files = try folder.setAsideFiles()
        #expect(files.count == 1101 && files.allSatisfy { $0.data == Data(($0.path == path ? "new" : "old").utf8) })
    }

    @Test func c4_listsOnlyWhatWasSetAside() throws {
        #expect(try folder.setAsideFiles() == [])
        #expect(folder.save(Data("one".utf8)) == .done)
        let old = "parktest-positions-unusable.json"
        let near = [
            "parktest-positions-unusable-client-notes.txt", "parktest-positions-unusable copy.json", "parktest-positions-unusable.json~",
            "parktest-positions-unusable-20270115T080000.000Z.json.txt", "parktest-positions-unusable-20270115.json",
        ]
        for name in [old, "parktest-positions.json.new", "other.json", "parktest-positions-2.json"] + near {
            try Data(name.utf8).write(to: URL(filePath: folder.path + "/" + name))
        }
        #expect(try folder.setAsideFiles() == [SetAsideFile(path: folder.path + "/" + old, data: Data(old.utf8))])
        #expect(chmod(folder.path + "/" + old, 0) == 0)
        #expect(try folder.setAsideFiles().map(\.data) == [nil])
    }

    @Test func knowsWhenTheMacAndAProcessStarted() throws {
        #expect(Starts.mac.flatMap(UUID.init(uuidString:)) != nil)
        let start = try #require(try Starts.process(getpid()))
        #expect(try Starts.process(getpid()) == start)
        #expect(abs(Date().timeIntervalSince1970 - Double(start) / 1_000_000) < 3600)
        #expect(try Starts.process(999_999) == nil)
    }

    @Test func bothClocksRunWhileTheMacIsAwake() {
        let (now, awake) = (DisplayReader.now, DisplayReader.awake)
        usleep(20_000)
        #expect(DisplayReader.now - now >= .milliseconds(20) && DisplayReader.awake - awake >= .milliseconds(20))
    }
}
