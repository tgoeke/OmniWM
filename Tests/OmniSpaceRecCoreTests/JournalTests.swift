import Foundation
import Testing
@testable import OmniSpaceRecCore

@Suite struct JournalTests {
    private func mode(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    private func read(_ folder: TemporaryFolder) throws -> (records: [Record], skipped: SkippedLines) {
        var records: [Record] = []
        let skipped = try JournalReader.forEach(in: folder.journal) { records.append($0) }
        return (records, skipped)
    }

    @Test func createsPrivateFolderAndFiles() throws {
        let folder = try TemporaryFolder()
        _ = try Journal(directory: folder.journal).append([Synthetic.mark(1)])
        #expect(try mode(folder.journal) == 0o700)
        for name in ["journal.jsonl", "journal.lock"] { #expect(try mode(folder.journal.appendingPathComponent(name)) == 0o600) }
    }

    @Test func narrowsExistingModes() throws {
        let folder = try TemporaryFolder(), files = FileManager.default
        try files.createDirectory(at: folder.journal, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o777])
        #expect(files.createFile(atPath: folder.current.path, contents: nil, attributes: [.posixPermissions: 0o666]))
        _ = try Journal(directory: folder.journal).append([Synthetic.mark(1)])
        #expect(try mode(folder.journal) == 0o700)
        #expect(try mode(folder.current) == 0o600)
    }

    @Test(arguments: ["journal.jsonl", "journal.lock"])
    func refusesASymbolicLinkToAFile(name: String) throws {
        let folder = try TemporaryFolder()
        let journal = try Journal(directory: folder.journal)
        let target = folder.root.appendingPathComponent("target")
        try Data("keep".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: folder.journal.appendingPathComponent(name), withDestinationURL: target)
        #expect(throws: JournalError.unsafePath(name)) { try journal.append([Synthetic.mark(1)]) }
        #expect(throws: JournalError.unsafePath(name)) { try JournalReader.forEach(in: folder.journal) { _ in } }
        #expect(try String(contentsOf: target, encoding: .utf8) == "keep")
    }

    @Test func refusesASymbolicLinkToAFolder() throws {
        let folder = try TemporaryFolder()
        let target = folder.root.appendingPathComponent("target")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.journal, withDestinationURL: target)
        #expect(throws: JournalError.unsafePath("the journal folder")) { try Journal(directory: folder.journal) }
        #expect(throws: JournalError.unsafePath("the journal folder")) {
            try Journal(directory: URL(fileURLWithPath: folder.journal.path + "/", isDirectory: true))
        }
    }

    @Test func leavesTheSharedFolderAsItIs() throws {
        let folder = try TemporaryFolder(), files = FileManager.default
        let shared = folder.root.appendingPathComponent("omnispacewm"), logs = shared.appendingPathComponent("osrec")
        _ = try Journal(directory: logs).append([Synthetic.mark(1)])
        #expect(try mode(logs) == 0o700)

        try files.removeItem(at: logs)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shared.path)
        let other = shared.appendingPathComponent("another-tool.log")
        try Data("keep".utf8).write(to: other)
        _ = try Journal(directory: logs).append([Synthetic.mark(1)])
        #expect(try mode(shared) == 0o755 && mode(logs) == 0o700)
        #expect(try String(contentsOf: other, encoding: .utf8) == "keep")
    }

    @Test func refusesASymbolicLinkInPlaceOfTheSharedFolder() throws {
        let folder = try TemporaryFolder()
        let shared = folder.root.appendingPathComponent("omnispacewm"), target = folder.root.appendingPathComponent("target")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: shared, withDestinationURL: target)
        let logs = shared.appendingPathComponent("osrec")
        #expect(throws: JournalError.unsafePath("the omnispacewm log folder")) { try Journal(directory: logs) }
        #expect(throws: JournalError.unsafePath("the omnispacewm log folder")) { try JournalReader.forEach(in: logs) { _ in } }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
    }

    /// `/` belongs to the system. It stands in for a shared folder that belongs to someone else.
    @Test func refusesASharedFolderOfAnotherUser() throws {
        #expect(throws: JournalError.unsafePath("the omnispacewm log folder")) { try Journal.openSharedFolder("/") }
    }

    @Test func aMissingSharedFolderReadsAsEmptyAndIsNotCreated() throws {
        let folder = try TemporaryFolder(), shared = folder.root.appendingPathComponent("omnispacewm")
        #expect(try JournalReader.forEach(in: shared.appendingPathComponent("osrec")) { _ in } == SkippedLines())
        #expect(!FileManager.default.fileExists(atPath: shared.path))
    }

    @Test func refusesAFifo() throws {
        let folder = try TemporaryFolder()
        let journal = try Journal(directory: folder.journal)
        #expect(mkfifo(folder.current.path, 0o600) == 0)
        #expect(throws: JournalError.unsafePath("journal.jsonl")) { try journal.append([Synthetic.mark(1)]) }
    }

    @Test func keepsATruncatedLastLineFromDamagingTheNextRecord() throws {
        let folder = try TemporaryFolder(), journal = try Journal(directory: folder.journal)
        _ = try journal.append([Synthetic.mark(1), Synthetic.mark(2)])
        let handle = try FileHandle(forWritingTo: folder.current)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"schema":2,"t":3,"ki"#.utf8))
        try handle.close()
        // AC1.4: readable before any repair.
        #expect(try read(folder).records.map(\.t) == [1, 2])
        #expect(try read(folder).skipped.total == 1)
        #expect(try journal.append([Synthetic.mark(4)]).foreignWrite)
        let after = try read(folder)
        #expect(after.records.map(\.t) == [1, 2, 4])
        #expect(after.skipped.total == 1)
    }

    @Test func completeLastLineWithoutNewlineIsKept() throws {
        let folder = try TemporaryFolder(), journal = try Journal(directory: folder.journal)
        _ = try journal.append([Synthetic.mark(1)])
        let size = try Data(contentsOf: folder.current).count
        #expect(truncate(folder.current.path, off_t(size - 1)) == 0)
        _ = try journal.append([Synthetic.mark(2)])
        let after = try read(folder)
        #expect(after.records.map(\.t) == [1, 2] && after.skipped.total == 0)
    }

    @Test func skipsAndCountsUnusableLines() throws {
        let folder = try TemporaryFolder()
        _ = try Journal(directory: folder.journal).append([Synthetic.mark(1)])
        var data = try Data(contentsOf: folder.current)
        data += Data([0xFF, 0xFE, 0x0A])
        data += Data("""
        not json
        {"schema":2,"t":2,"kind":"future"}
        {"schema":3,"t":2,"kind":"mark"}
        {"schema":2,"t":2,"kind":"snapshot"}
        {"schema":2,"t":9223372036854775807,"kind":"mark"}

        {"schema":2,"t":3,"kind":"mark","unknownField":true}

        """.utf8)
        data += Data(repeating: 0x61, count: JournalReader.maxLineBytes + 1) + Data([0x0A])
        try data.write(to: folder.current)
        let result = try read(folder)
        #expect(result.records.map(\.t) == [1, 3])
        #expect(result.skipped == SkippedLines(total: 7, otherFormat: 1))
    }

    /// The first version of the format named things differently. Its lines are counted, left as they are, and never read.
    @Test func explainsAJournalInTheOldFormat() throws {
        let folder = try TemporaryFolder(), now: Int64 = 100_000
        let old = Data("""
        {"kind":"start","omniwmVersion":"0.9.6","protocolVersion":25,"recorderVersion":"0.1.0","schema":1,"t":1000}
        {"from":1000,"kind":"gap","reason":"omniwm_not_running","schema":1,"t":2000,"to":2000}

        """.utf8)
        _ = try Journal(directory: folder.journal)
        try old.write(to: folder.current)

        let report = try Doctor.report(directory: folder.journal, hours: 1, now: now)
        #expect(report.exitStatus == 2 && report.skippedLines == 2 && report.gaps.isEmpty && report.firstRecord == nil)
        #expect(report.text().contains("2 of the skipped lines are in another version of the recording format"))
        func status() -> Status {
            Status.collect(directory: folder.journal, agent: LaunchAgent(folder: folder.root, runner: ScriptedRunner { _ in .exited(1) }),
                           locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10), now: now)
        }
        #expect(status().text.contains("Unreadable lines: 2, 2 of them in another version of the recording format"))
        #expect(status().lastRecordAge == nil && status().lastGapReason == nil)

    }

    @Test(arguments: ["journal.jsonl", "journal.1.jsonl"])
    func refusesToWriteBesideAnOldRecording(name: String) throws {
        let folder = try TemporaryFolder(), files = FileManager.default
        let journal = try Journal(directory: folder.journal, maxBytes: 1)
        _ = try journal.append([Synthetic.mark(1)])
        // An unreadable line before it must not hide the old one.
        let old = Data("cut off\n{\"kind\":\"mark\",\"schema\":1,\"t\":1000}\n".utf8), file = folder.journal.appendingPathComponent(name)
        try old.write(to: file)
        let before = try files.contentsOfDirectory(atPath: folder.journal.path).sorted()
        #expect(throws: JournalError.oldFormat) { try Journal(directory: folder.journal) }
        #expect(throws: JournalError.oldFormat, "it appeared later, and rotation would replace it") { try journal.append([Synthetic.mark(2)]) }
        #expect(try Data(contentsOf: file) == old)
        #expect(try files.contentsOfDirectory(atPath: folder.journal.path).sorted() == before)
    }

    /// Far below the size at which the journal is rotated. The last line is cut off, and must not be completed either.
    @Test(arguments: [false, true])
    func refusesToAppendToAnOldRecording(hasWritten: Bool) throws {
        let folder = try TemporaryFolder(), journal = try Journal(directory: folder.journal)
        if hasWritten { _ = try journal.append([Synthetic.mark(1)]) }
        let old = Data("{\"kind\":\"mark\",\"schema\":1,\"t\":1000}\n{\"kind\":".utf8)
        try old.write(to: folder.current)
        for _ in 0 ..< 2 { #expect(throws: JournalError.oldFormat) { try journal.append([Synthetic.mark(2)]) } }
        #expect(try Data(contentsOf: folder.current) == old)
    }

    /// The fields can be in another order or spaced if another program has written the file again.
    @Test(arguments: [#"{"kind":"mark","t":1000,"schema":1}"#, #"{ "schema" : 1, "t" : 1000 }"#,
                      #"{"kind":"mark","t":1000,"metadata":{"schema":2,"v":0},"schema":1}"#])
    func findsAnOldRecordInAnyNotation(line: String) throws {
        let folder = try TemporaryFolder(), journal = try Journal(directory: folder.journal, maxBytes: 1)
        _ = try journal.append([Synthetic.mark(1)])
        let old = Data((line + "\n").utf8)
        try old.write(to: folder.previous)
        #expect(throws: JournalError.oldFormat) { try Journal(directory: folder.journal) }
        #expect(throws: JournalError.oldFormat) { try journal.append([Synthetic.mark(2)]) }
        #expect(try Data(contentsOf: folder.previous) == old)
    }

    @Test func textThatLooksLikeTheOldFormatIsHarmless() throws {
        let folder = try TemporaryFolder()
        _ = try Journal(directory: folder.journal).append([Synthetic.mark(1, source: #""schema":1,"#)])
        _ = try Journal(directory: folder.journal).append([Synthetic.mark(2)])
        #expect(try read(folder).records.count == 2)
    }

    @Test func recordsUseTheNewNames() throws {
        let folder = try TemporaryFolder()
        var start = Record(t: 1, kind: .start)
        (start.appVersion, start.appBundleId) = ("1.0", RunningAppLocator.bundleId)
        _ = try Journal(directory: folder.journal).append([start])
        #expect(try String(contentsOf: folder.current, encoding: .utf8)
            == #"{"appBundleId":"works.summitcode.omnispacewm","appVersion":"1.0","kind":"start","schema":2,"t":1}"# + "\n")
        #expect(OmniSpaceFailure.notRunning.rawValue == "app_not_running")
    }

    @Test func reportsForeignWritesAndRotation() throws {
        let folder = try TemporaryFolder()
        let line = try JSONEncoder().encode(Synthetic.mark(1)).count + 1
        let a = try Journal(directory: folder.journal, maxBytes: line * 3), b = try Journal(directory: folder.journal, maxBytes: line * 3)
        #expect(try a.append([Synthetic.mark(1)]) == AppendResult(rotated: false, foreignWrite: false))
        #expect(try a.append([Synthetic.mark(2)]) == AppendResult(rotated: false, foreignWrite: false))
        #expect(try b.append([Synthetic.mark(3)]) == AppendResult(rotated: false, foreignWrite: false))
        // Exactly at the limit there is no rotation; the next line crosses it.
        #expect(!FileManager.default.fileExists(atPath: folder.previous.path))
        #expect(try a.append([Synthetic.mark(4)]) == AppendResult(rotated: true, foreignWrite: true))
        #expect(try b.append([Synthetic.mark(5)]) == AppendResult(rotated: false, foreignWrite: true))
        #expect(try mode(folder.previous) == 0o600)
        #expect(try read(folder).records.map(\.t) == [1, 2, 3, 4, 5])
    }

    @Test func keepsOnlyOnePreviousFile() throws {
        let folder = try TemporaryFolder(), journal = try Journal(directory: folder.journal, maxBytes: 1)
        for t: Int64 in 1 ... 4 { _ = try journal.append([Synthetic.mark(t)]) }
        #expect(try read(folder).records.map(\.t) == [3, 4])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.journal.path).count == 3)
    }

    @Test func recoversWhenTheFolderIsDeleted() throws {
        let folder = try TemporaryFolder(), journal = try Journal(directory: folder.journal)
        _ = try journal.append([Synthetic.mark(1)])
        try FileManager.default.removeItem(at: folder.journal)
        #expect(try journal.append([Synthetic.mark(2)]).foreignWrite)
        #expect(try read(folder).records.map(\.t) == [2])
    }

    @Test func missingFolderReadsAsEmptyAndIsNotCreated() throws {
        let folder = try TemporaryFolder()
        #expect(try read(folder).records.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.journal.path))
    }

    /// Each exit test body runs in its own process.
    private func writeFromFourProcesses(to folder: TemporaryFolder, maxBytes: Int) async {
        func writer(_ id: Int) async {
            await #expect(processExitsWith: .success) { [path = folder.journal.path as String, id = id as Int, maxBytes = maxBytes as Int] in
                let journal = try Journal(directory: URL(fileURLWithPath: path), maxBytes: maxBytes)
                for n in 0 ..< 200 {
                    _ = try journal.append([Synthetic.mark(Int64(id * 1000 + n), source: String(repeating: "x", count: n * 7))])
                }
            }
        }
        async let a: Void = writer(1), b: Void = writer(2), c: Void = writer(3), d: Void = writer(4)
        _ = await (a, b, c, d)
    }

    /// macOS reports ENOENT to some of the processes that create one file at the same time.
    @Test func simultaneousFirstWritesAllSucceed() async throws {
        let folder = try TemporaryFolder()
        for round in 0 ..< 50 {
            let directory = folder.root.appendingPathComponent("round-\(round)")
            try await withThrowingTaskGroup(of: Void.self) { group in
                for t: Int64 in 1 ... 6 {
                    group.addTask { _ = try Journal(directory: directory).append([Synthetic.mark(t)]) }
                }
                try await group.waitForAll()
            }
            var times: Set<Int64> = []
            _ = try JournalReader.forEach(in: directory) { times.insert($0.t) }
            #expect(times == Set(1 ... 6))
        }
    }

    @Test func separateProcessesLoseNothing() async throws {
        let folder = try TemporaryFolder()
        await writeFromFourProcesses(to: folder, maxBytes: 4 * 1024 * 1024)
        let result = try read(folder)
        #expect(result.skipped.total == 0)
        for id: Int64 in 1 ... 4 {
            #expect(result.records.map(\.t).filter { $0 / 1000 == id } == (0 ..< 200).map { id * 1000 + $0 })
        }
    }

    @Test func rotationDuringConcurrentWritesAndReadsKeepsLinesWhole() async throws {
        let folder = try TemporaryFolder(), limit = 60_000
        async let writing: Void = writeFromFourProcesses(to: folder, maxBytes: limit)
        for _ in 0 ..< 100 {
            #expect(try read(folder).skipped.total == 0)
            try await Task.sleep(for: .milliseconds(10))
        }
        await writing
        let result = try read(folder)
        #expect(result.skipped.total == 0)
        #expect(FileManager.default.fileExists(atPath: folder.previous.path))
        for url in [folder.current, folder.previous] { #expect(try Data(contentsOf: url).count <= limit) }
        // The retained records of each writer are its last ones, without holes.
        for id: Int64 in 1 ... 4 {
            let kept = result.records.map(\.t).filter { $0 / 1000 == id }
            #expect(kept == Array((0 ..< 200).map { id * 1000 + $0 }.suffix(kept.count)))
        }
    }
}
