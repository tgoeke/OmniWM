import CVirtualDisplay
import Dispatch
import Foundation
import OmniparkCore
import OmniparkSettings
import TestAppCore
import Testing

@testable import OmniparkMac

/// None of these creates a display.
@Suite struct OmniparkMacTests {
    @Test func thisMacOSHasThePrivateParts() {
        #expect(CVirtualDisplayMissingParts() == [])
        #expect(canNumberAccessibilityWindows)
        #expect(OpenWindows() != nil)
    }

    @Test func aLockIsHeldOnceAndFreedWithItsFile() async throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID()).lock").path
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
        let file = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID()).plist")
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
        let program = try start("echo \"$OMNIPARK_SETTINGS\"", settings)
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
        let root = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let command = root.appending(path: ".build/out/Products/Release/parktest")
        #expect(TestAppProcess.program(.fighter, for: command) == nil)
        let folder = root.appending(path: ".build/test-apps/Omnipark Test Fighter.app/Contents/MacOS")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appending(path: "omnipark-test-fighter")
        #expect(FileManager.default.createFile(
            atPath: program.path, contents: nil, attributes: [.posixPermissions: 0o700]))
        #expect(TestAppProcess.program(.fighter, for: command)?.lastPathComponent == "omnipark-test-fighter")
        #expect(TestAppProcess.program(.reopener, for: command) == nil)
        #expect(TestAppProcess.program(.fighter, for: root.appending(path: "bin/parktest")) == nil)
    }
}

/// Everything is written to a temporary folder.
@Suite final class SavedFolderTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID())")
    private lazy var folder = SavedFolder(path: root.path + "/omnipark")

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func mode(_ path: String) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    }

    private var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    @Test func c4_savesReplacesAndDeletes() throws {
        #expect(try folder.read() == nil)
        #expect(folder.save(Data("one".utf8)))
        let large = Data(repeating: 7, count: 300_000)
        #expect(folder.save(large))
        #expect(try folder.read() == large)
        #expect(names == ["parktest-positions.json"])
        #expect(folder.delete() == .deleted && folder.delete() == .deleted)
        #expect(try folder.read() == nil && names == [])
    }

    @Test func c5_onlyTheOwnerCanReadIt() throws {
        // As if somebody had opened the folder, and an earlier crash had left half a file.
        try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: false)
        #expect(chmod(folder.path, 0o777) == 0)
        try Data("half".utf8).write(to: URL(filePath: folder.file + ".new"))
        #expect(chmod(folder.file + ".new", 0o666) == 0)
        #expect(folder.save(Data("one".utf8)))
        #expect(try mode(folder.path) == 0o700 && mode(folder.file) == 0o600)
        #expect(names == ["parktest-positions.json"])
    }

    @Test func c4_aFailedSaveKeepsTheEarlierFile() throws {
        #expect(folder.save(Data("one".utf8)))
        // A folder in the way of the new file.
        try FileManager.default.createDirectory(atPath: folder.file + ".new", withIntermediateDirectories: false)
        #expect(!folder.save(Data("two".utf8)))
        #expect(try folder.read() == Data("one".utf8))
        #expect(!SavedFolder(path: root.path + "/no/such").save(Data()))
    }

    @Test func c5_followsNoLink() throws {
        let other = root.appending(path: "other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(atPath: folder.path, withDestinationPath: other.path)
        #expect(!folder.save(Data("one".utf8)))
        try FileManager.default.removeItem(atPath: folder.path)
        try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: false)
        try Data("other".utf8).write(to: other.appending(path: "file"))
        try FileManager.default.createSymbolicLink(
            atPath: folder.file, withDestinationPath: other.appending(path: "file").path)
        #expect(throws: Unreadable.self) { try folder.read() }
        #expect(!folder.save(Data("two".utf8)) && folder.delete() == .replaced && folder.setAside(at: Date()) == nil)
        #expect(names == ["parktest-positions.json"])
        #expect(try Data(contentsOf: other.appending(path: "file")) == Data("other".utf8))
    }

    /// `parktest` has read or saved one, and then somebody puts another one there or changes it.
    @Test(arguments: [true, false]) func c5_keepsAFileThatItDidNotRead(isNew: Bool) throws {
        func change() throws {
            if isNew { unlink(folder.file) }
            try Data("another".utf8).write(to: URL(filePath: folder.file))
        }
        #expect(folder.save(Data("one".utf8)))
        try change()
        #expect(folder.delete() == .replaced && folder.setAside(at: Date()) == nil && names == ["parktest-positions.json"])
        #expect(try Data(contentsOf: URL(filePath: folder.file)) == Data("another".utf8))
        // Both are kept.
        #expect(folder.save(Data("two".utf8)))
        #expect(try folder.read() == Data("two".utf8))
        #expect(try folder.setAsideFiles().map(\.data) == [Data("another".utf8)] && names.count == 2)
    }

    @Test func c5_savesNothingOverAFileThatItNeverRead() throws {
        #expect(folder.save(Data("one".utf8)))
        let other = SavedFolder(path: folder.path)
        #expect(!other.save(Data("two".utf8)) && other.delete() == .replaced && other.setAside(at: Date()) == nil)
        #expect(try other.read() == Data("one".utf8) && names == ["parktest-positions.json"])
        #expect(other.delete() == .deleted && names == [])
    }

    @Test func c9_setsAFileAside() throws {
        for text in ["one", "two"] {
            #expect(folder.save(Data(text.utf8)))
            let aside = try #require(folder.setAside(at: Date()))
            #expect(try Data(contentsOf: URL(filePath: aside)) == Data(text.utf8))
            #expect(try folder.read() == nil && mode(aside) == 0o600)
        }
        #expect(folder.setAside(at: Date()) == nil)
    }

    /// As if several programs did it in the same millisecond. Each file has its own text, and none may be lost.
    @Test func c3_replacesNoFileAlsoWhenSeveralProgramsSetOneAside() throws {
        #expect(folder.save(Data("first".utf8)) && folder.setAside(at: .distantPast) != nil)
        let (path, date) = (folder.path, Date())
        let (programs, files) = (8, 25)
        DispatchQueue.concurrentPerform(iterations: programs) { program in
            let folder = SavedFolder(path: path)
            func setAside() { if (try? folder.read()) != nil { _ = folder.setAside(at: date) } }
            for file in 0..<files {
                let own = "\(path)/own-\(program)"
                try? Data("\(program) \(file)".utf8).write(to: URL(filePath: own))
                // Until no other program has a file there.
                var tries = 0
                while renamex_np(own, folder.file, UInt32(RENAME_EXCL)) != 0, tries < 100_000 {
                    tries += 1
                    setAside()
                }
                setAside()
            }
        }
        if try folder.read() != nil { _ = folder.setAside(at: date) }
        let texts = try folder.setAsideFiles().map { String(decoding: try #require($0.data), as: UTF8.self) }
        #expect(texts.count == programs * files + 1)
        #expect(Set(texts) == Set((0..<programs).flatMap { program in (0..<files).map { "\(program) \($0)" } } + ["first"]))
    }

    @Test func c3_theNamesSortByTime() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var paths: [String] = []
        for seconds in [0, 0, 0, 1, 1, 60, 86_400, 40_000_000] {
            #expect(folder.save(Data("x".utf8)))
            paths.append(try #require(folder.setAside(at: start + TimeInterval(seconds))))
        }
        #expect(paths == paths.sorted() && Set(paths).count == paths.count)
        #expect(paths[0].hasSuffix("/parktest-positions-unusable-20270115T080000.000Z.json"))
        #expect(try folder.setAsideFiles().map(\.path) == paths)
    }

    /// More than there are milliseconds in a second.
    @Test func c3_findsANameHoweverManyAreTaken() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(folder.save(Data("new".utf8)))
        for count in 1...1100 {
            let name = "parktest-positions-unusable-20270115T080000.000Z\(count > 1 ? "_\(count)" : "").json"
            try Data("old".utf8).write(to: URL(filePath: folder.path + "/" + name))
        }
        let path = try #require(folder.setAside(at: date))
        #expect(path.hasSuffix("/parktest-positions-unusable-20270115T080000.000Z_1101.json"))
        let files = try folder.setAsideFiles()
        #expect(files.count == 1101 && files.allSatisfy { $0.data == Data(($0.path == path ? "new" : "old").utf8) })
    }

    @Test func c4_listsOnlyWhatWasSetAside() throws {
        #expect(try folder.setAsideFiles() == [])
        #expect(folder.save(Data("one".utf8)))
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
