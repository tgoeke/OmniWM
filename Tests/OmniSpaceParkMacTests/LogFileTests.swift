import Dispatch
import Foundation
import OmniSpaceParkCore
import Synchronization
import Testing

@testable import OmniSpaceParkMac

/// The criteria are those of story S1.10. Everything is written to a temporary folder.
@Suite final class LogFileTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ospark-log-\(UUID())")
    private var folder: LogFolder { LogFolder(path: root.path + "/Library/Logs/omnispacewm/ospark") }

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func log(
        at seconds: Double = 0, patience: Duration = .seconds(5),
        write: @escaping LogFile.Write = Darwin.write
    ) -> LogFile {
        LogFile(
            tool: "parktest", patience: patience, in: folder, date: Date(timeIntervalSince1970: 1_800_000_000 + seconds),
            pid: 42, write: write)
    }

    private func names(_ folder: LogFolder) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: true)
    }

    private func put(_ name: String, _ text: String = "old") throws {
        try Data(text.utf8).write(to: URL(filePath: folder.path + "/" + name))
    }

    /// The first line of a real log.
    private let start = RunLog.marker + "parktest --all, process 7, started today\n"

    private func mode(_ path: String) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    }

    // MARK: 1

    @Test func c1_eachTextIsWrittenOnceTheRunHasWaited() throws {
        let log = log()
        for (text, all) in [(start, start), ("two é\n", start + "two é\n")] {
            log.write(text)
            log.catchUp()
            #expect(try String(contentsOfFile: log.path, encoding: .utf8) == all)
        }
        #expect(log.close() == nil)
        #expect(folder.last() == .found(path: log.path, text: Data((start + "two é\n").utf8)))
        #expect(log.path.hasSuffix("/20270115T080000.000Z-parktest-42.log"))
    }

    /// With a real process and a real `kill -9`, while an application does not answer.
    @Test func c1_aKilledRunLeavesEverythingUpToThatMoment() throws {
        let (text, status) = try endProbe(with: [SIGKILL])
        #expect(status == SIGKILL && text.hasSuffix("asked to move to (300, 0). Its place is not known\n"))
    }

    /// `restore` and `gather-windows` still end at once and with the same status, but the log says why.
    @Test(arguments: [SIGINT, SIGTERM, SIGHUP, SIGQUIT])
    func c1_anInterruptedRunHasALastLine(_ number: Int32) throws {
        let (text, status) = try endProbe(with: [number])
        #expect(status == number && text.hasSuffix("  The run was INTERRUPTED by signal \(number), so it has no result\n"))
    }

    /// The run ends by itself while the signal still writes the last line on a slow disk.
    @Test func c1_theEndOfTheRunDoesNotCutOffAnInterruption() throws {
        let (text, status) = try endProbe(with: [], requests: 0)
        #expect(status == SIGINT && text.hasSuffix("  The run was INTERRUPTED by signal 2, so it has no result\n"))
    }

    /// After `nohup`, a closed terminal window must still end nothing.
    @Test func c1_anIgnoredSignalStaysIgnored() throws {
        let (text, status) = try endProbe(with: [SIGHUP, SIGKILL], through: "/usr/bin/nohup")
        #expect(status == SIGKILL && !text.contains("INTERRUPTED"))
    }

    /// Starts a real process that asks an invented window to move 300 times and gets no answer to the last request.
    /// Gives its log, and the signal that ended it.
    private func endProbe(with signals: [Int32], through starter: String? = nil, requests: Int = 300) throws -> (text: String, status: Int32) {
        let program = try #require(Bundle(for: LogFileTests.self).executableURL).resolvingSymlinksInPath()
        var products = program
        while !FileManager.default.isExecutableFile(atPath: products.appending(path: "LogProbe").path) {
            products.deleteLastPathComponent()
            try #require(products.path != "/")
        }
        let home = root.resolvingSymlinksInPath()
        let (process, output) = (Process(), Pipe())
        let probe = products.appending(path: "LogProbe")
        process.executableURL = starter.map { URL(filePath: $0) } ?? probe
        process.arguments = (starter == nil ? [] : [probe.path]) + [home.path, "\(requests)"]
        // macOS gives this folder to a program instead of the real home folder.
        process.environment = ["CFFIXED_USER_HOME": home.path]
        process.standardOutput = output
        try process.run()
        let answer = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        for number in signals {
            kill(process.processIdentifier, number)
            // Time for one that should do nothing.
            if number != signals.last { Thread.sleep(forTimeInterval: 0.3) }
        }
        process.waitUntilExit()
        #expect(answer == (requests > 0 ? "waiting\n" : "") && process.terminationReason == .uncaughtSignal)

        guard case .found(_, let data) = folder.last() else { throw CocoaError(.fileNoSuchFile) }
        let text = String(decoding: data, as: UTF8.self)
        for number in 0...requests where number > 0 { #expect(text.contains("asked to move to (\(number), 0)")) }
        #expect(text.components(separatedBy: "the request took").count - 1 == max(0, requests - 1))
        #expect(text.hasSuffix("\n") && !text.contains("Result"))
        return (text, process.terminationStatus)
    }

    // MARK: 4

    @Test func c4_onlyTheOwnerCanReadIt() throws {
        try makeFolder()
        #expect(chmod(folder.path, 0o777) == 0)
        let log = log()
        log.write("one\n")
        log.catchUp()
        #expect(try mode(folder.path) == 0o700 && mode(log.path) == 0o600)
    }

    /// The folder above it is shared with the app and its other tools.
    @Test func theSharedFolderStaysAsItIs() throws {
        let shared = (folder.path as NSString).deletingLastPathComponent
        let other = LogFolder.name(tool: "parktest", date: Date(timeIntervalSince1970: 1), pid: 7)
        try FileManager.default.createDirectory(atPath: shared, withIntermediateDirectories: true)
        try Data(start.utf8).write(to: URL(filePath: shared + "/" + other))
        #expect(chmod(shared, 0o755) == 0)
        for second in 0..<(LogFolder.mostLogs + 2) {
            let log = log(at: Double(second))
            log.write(start)
            #expect(log.close() == nil)
        }
        #expect(try mode(shared) == 0o755 && mode(folder.path) == 0o700 && names(folder).count == LogFolder.mostLogs)
        #expect(try FileManager.default.contentsOfDirectory(atPath: shared).sorted() == [other, "ospark"])
    }

    @Test func aMissingSharedFolderIsMadeForTheOwnerOnly() throws {
        let log = log()
        log.write(start)
        #expect(log.close() == nil)
        #expect(try mode((folder.path as NSString).deletingLastPathComponent) == 0o700 && mode(folder.path) == 0o700)
    }

    // MARK: 5

    @Test func c5_saysSoIfTheFolderCannotBeWritten() throws {
        // A file is in the way of the folder.
        try Data().write(to: root.appending(path: "Library"))
        let log = log()
        log.write("one\n")
        #expect(log.close() == "There is no log of this run, because it could not be written in \(folder.path)")
        #expect(folder.last() != .found(path: log.path, text: Data()))
    }

    @Test func c5_saysSoIfTheFolderIsReadOnly() throws {
        try makeFolder()
        #expect(chflags(folder.path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(folder.path, 0) }
        let log = log()
        log.write("one\n")
        #expect(log.close()?.hasPrefix("There is no log of this run") == true)
    }

    /// The owner took the permission away. The log must not give it back to itself.
    @Test func c5_leavesAReadOnlyFolderAsItIs() throws {
        try makeFolder()
        #expect(chmod(folder.path, 0o500) == 0)
        defer { chmod(folder.path, 0o700) }
        let log = log()
        log.write("one\n")
        #expect(log.close()?.hasPrefix("There is no log of this run") == true)
        #expect(try mode(folder.path) == 0o500 && names(folder) == [])
    }

    /// After `room` bytes, as macOS does.
    private func fullDisk(room: Int) -> LogFile.Write {
        let left = Atomic(room)
        return { file, bytes, count in
            let now = left.load(ordering: .relaxed)
            guard now > 0 else {
                errno = ENOSPC
                return -1
            }
            let written = Darwin.write(file, bytes, min(now, count))
            left.store(now - written, ordering: .relaxed)
            return written
        }
    }

    @Test func c5_aFullDiskStopsNothing() throws {
        let part = log(write: fullDisk(room: 6))
        for text in ["one\n", "two\n", "three\n"] { part.write(text) }
        #expect(part.close() == "The log of this run is not complete: \(part.path)")
        #expect(try String(contentsOfFile: part.path, encoding: .utf8) == "one\ntw")
        // Nothing at all fits, so no empty log is left.
        let none = log(at: 1, write: fullDisk(room: 0))
        none.write("one\n")
        #expect(none.close()?.hasPrefix("There is no log of this run") == true)
        #expect(try names(folder).count == 1)
    }

    /// The disk does not answer at all. The whole run is held up only once, however much it writes.
    @Test func c5_aSlowDiskHoldsUpARunOnlyForAMoment() throws {
        let answer = DispatchSemaphore(value: 0)
        let log = log(patience: .milliseconds(200)) { file, bytes, count in
            answer.wait()
            answer.signal()
            return Darwin.write(file, bytes, count)
        }
        let start = ContinuousClock.now
        for number in 0..<1000 {
            log.write("\(number)\n")
            log.catchUp()
        }
        #expect(ContinuousClock.now - start < .seconds(1))
        #expect(log.close()?.hasPrefix("There is no log of this run") == true)
        #expect(ContinuousClock.now - start < .milliseconds(1500))
        answer.signal()
        // The disk is back. Nothing was lost or written in another order.
        #expect(log.close() == nil)
        #expect(try String(contentsOfFile: log.path, encoding: .utf8) == (0..<1000).map { "\($0)\n" }.joined())
    }

    /// A request to a window comes right after this.
    @Test func c5_writingWaitsForNothing() {
        let answer = DispatchSemaphore(value: 0)
        let log = log { file, bytes, count in
            answer.wait()
            answer.signal()
            return Darwin.write(file, bytes, count)
        }
        let start = ContinuousClock.now
        log.write("one\n")
        #expect(ContinuousClock.now - start < .seconds(1))
        answer.signal()
        #expect(log.close() == nil)
    }

    /// Ordinary writing must take no time worth mentioning, because every request waits for it.
    @Test func c5_writingIsQuick() {
        let log = log()
        let start = ContinuousClock.now
        for number in 0..<2000 {
            log.write("line \(number) with about as much text as an ordinary one has\n")
            log.catchUp()
        }
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(log.close() == nil)
    }

    // MARK: 6

    @Test func c6_deletesOnlyOldLogs() throws {
        try makeFolder()
        let old = (0..<60).map { LogFolder.name(tool: $0 % 2 == 0 ? "parktest" : "gather-windows", date: Date(timeIntervalSince1970: Double($0)), pid: 7) }
        for name in old { try put(name, start) }
        // The owner's, and some that only look similar.
        let others = [
            ".DS_Store", "notes.log", "19700101T000000.000Z-parktest-7.log.bak", "19700101T000000.000Z-parktest-7.txt",
            "x19700101T000000.000Z-parktest-7.log", "19700101T000000.000Z-osrec-7.log", "19700101T000000.000Z-parktest-.log",
            "19700101T000000.000Z-parktest-7.log\n",
            // The name is right, but not what is in it.
            "19700101T000000.500Z-parktest-7.log",
        ]
        // Even with the first line that a log had before it got its marker.
        for name in others { try put(name, "parktest notes, process 7, started by hand\n") }
        // Not files, although the names fit.
        let outside = root.appending(path: "outside.log")
        try Data("keep".utf8).write(to: outside)
        let (link, directory) = ("19700101T000000.000Z-parktest-8.log", "19700101T000000.000Z-parktest-9.log")
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/" + link, withDestinationPath: outside.path)
        try FileManager.default.createDirectory(atPath: folder.path + "/" + directory, withIntermediateDirectories: false)

        let log = log()
        log.write("new\n")
        #expect(log.close() == nil)
        let own = (log.path as NSString).lastPathComponent
        #expect(try names(folder) == (old.suffix(49) + others + [link, directory, own]).sorted())
        #expect(try Data(contentsOf: outside) == Data("keep".utf8))
    }

    /// `RunLog` writes the first line, and the folder must know it again.
    @Test func c6_deletesWhatARunWrote() throws {
        for (second, tool) in [(0.0, "parktest"), (1, "gather-windows")] {
            let file = LogFile(
                tool: tool, patience: .seconds(5), in: folder, date: Date(timeIntervalSince1970: second), pid: 42, write: Darwin.write)
            #expect(RunLog("\(tool) --all", pid: 42, to: file, start: Date()).finish("x", status: 0) == nil)
        }
        for second in 2..<51 {
            let name = LogFolder.name(tool: "parktest", date: Date(timeIntervalSince1970: Double(second)), pid: 7)
            try put(name, start)
        }
        let log = log()
        log.write("new\n")
        #expect(log.close() == nil)
        #expect(try names(folder).count == 50 && names(folder).allSatisfy { !$0.hasSuffix("-42.log") || log.path.hasSuffix($0) })
    }

    /// The clock was set back, so the log of this run seems to be the oldest.
    @Test func c6_neverDeletesTheLogOfThisRun() throws {
        try makeFolder()
        for second in 0..<50 {
            let name = LogFolder.name(tool: "parktest", date: Date(timeIntervalSince1970: 1_900_000_000 + Double(second)), pid: 7)
            try put(name, start)
        }
        let log = log()
        log.write(start)
        #expect(log.close() == nil)
        #expect(try names(folder).count == 50)
        #expect(FileManager.default.fileExists(atPath: log.path))
        #expect(folder.last() == .found(path: log.path, text: Data(start.utf8)))
    }

    @Test func c6_followsNoLinkToAnotherFolder() throws {
        let other = root.appending(path: "other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
        let old = LogFolder.name(tool: "parktest", date: Date(timeIntervalSince1970: 0), pid: 7)
        try Data("old".utf8).write(to: other.appending(path: old))
        try FileManager.default.createDirectory(atPath: (folder.path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder.path, withDestinationPath: other.path)
        let log = log()
        log.write("one\n")
        #expect(log.close()?.hasPrefix("There is no log") == true)
        #expect(folder.last() == .unreadable(path: folder.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: other.path) == [old])
    }

    // MARK: parktest log

    @Test func printsTheNewestLogAndChangesNothing() throws {
        #expect(folder.last() == .none)
        #expect(folder.last().answer(for: folder).status == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == [])
        try makeFolder()
        for (second, tool) in [(1, "parktest"), (2, "parktest"), (3, "gather-windows")] {
            try put(LogFolder.name(tool: tool, date: Date(timeIntervalSince1970: Double(second)), pid: 7), start + "log \(second)")
        }
        try put("zzz.log")
        let before = try names(folder)
        let answer = folder.last().answer(for: folder)
        #expect(answer.text == "\(folder.path)/19700101T000003.000Z-gather-windows-7.log\n\n\(start)log 3" && answer.status == 0)
        #expect(try names(folder) == before)
    }

    /// A file of the owner that has the name of a log can have a title in it.
    @Test func printsNoFileWithoutTheMarker() throws {
        try makeFolder()
        let name = LogFolder.name(tool: "parktest", date: Date(timeIntervalSince1970: 1), pid: 7)
        try put(name, start)
        for (second, text) in [(2.0, "parktest notes, process 7, started by hand\n"), (3, ""), (4, " " + start)] {
            try put(LogFolder.name(tool: "parktest", date: Date(timeIntervalSince1970: second), pid: 7), text)
        }
        #expect(folder.last() == .found(path: folder.path + "/" + name, text: Data(start.utf8)))
        try FileManager.default.removeItem(atPath: folder.path + "/" + name)
        #expect(folder.last() == .none)
    }

    @Test func theFolderIsTheOneInTheDocument() throws {
        #expect(LogFolder.standard.path == URL.homeDirectory.path + "/Library/Logs/omnispacewm/ospark")
        let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let document = try String(contentsOf: project.appending(path: "docs/parktest-logs.md"), encoding: .utf8)
        #expect(document.contains("writes a text file in `~/Library/Logs/omnispacewm/ospark`."))
        #expect(
            document.contains(
                "## Keep or Remove Logs\n\n\(LogFolder.mostLogs) logs are kept. "
                    + "Each new one deletes the oldest beyond that."))
        #expect(document.contains("\n```sh\nrm -r ~/Library/Logs/omnispacewm/ospark\n```\n"))
    }
}
