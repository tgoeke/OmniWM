import Darwin
import Foundation
import Testing
@testable import OmniSpaceRecCore

/// Runs the built `osrec` with the synthetic CLI and a temporary journal folder.
@Suite struct OmniSpaceRecExecutableTests {
    let logs = FileManager.default.temporaryDirectory.appendingPathComponent("osrec-e2e-\(UUID().uuidString)")

    /// The products folder is some levels above the resource bundle, depending on the build system.
    static let executable: URL = {
        var folder = Bundle.module.bundleURL
        while folder.path != "/" {
            folder.deleteLastPathComponent()
            let candidate = folder.appendingPathComponent("osrec")
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isFolder), !isFolder.boolValue { return candidate }
        }
        preconditionFailure("the build must produce osrec next to the test bundle")
    }()

    func start(_ arguments: [String], cli: FakeCLI? = nil, home: URL? = nil, variables: [String: String] = [:], program: URL = executable) throws -> (process: Process, output: Pipe) {
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["OSREC_LOG_DIR"] = home == nil ? logs.path : nil
        if let home { environment["CFFIXED_USER_HOME"] = home.path }
        environment["OSREC_OSCTL"] = cli?.path
        process.environment = environment.merging(variables) { $1 }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        return (process, output)
    }

    func run(_ arguments: [String], cli: FakeCLI? = nil, home: URL? = nil, variables: [String: String] = [:]) throws -> (status: Int32, text: String) {
        let (process, output) = try start(arguments, cli: cli, home: home, variables: variables)
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }

    func records() throws -> [Record] {
        var result: [Record] = []
        _ = try JournalReader.forEach(in: logs) { result.append($0) }
        return result
    }

    /// Polls, because the recorder is a separate process. Fails only after a generous limit.
    func waitFor(_ what: String, _ condition: ([Record]) -> Bool) async throws {
        for _ in 0..<300 {
            if condition(try records()) { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("timed out waiting for \(what)")
    }

    /// AC1.1 and AC1.2 against the real executable.
    @Test func recordsAcrossARestartWithoutTitles() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let fake = try FakeCLI()
        let (process, output) = try start(["run"], cli: fake)
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        try await waitFor("an event-driven diff") { $0.contains { $0.kind == .diff && $0.diff?.unavailable.contains("windows") == false } }

        try fake.set(mode: "down")
        try fake.setUp(false)
        try await waitFor("a gap") { $0.contains { $0.kind == .gap } }
        try fake.setUp(true)
        try fake.set(mode: "ok")
        try await waitFor("a full snapshot after the gap") { records in
            guard let gap = records.lastIndex(where: { $0.kind == .gap }) else { return false }
            return records[gap...].contains { $0.kind == .snapshot && $0.snapshot?.windows.isEmpty == false }
        }
        let mark = try run(["mark", "--source", "test"], cli: fake)
        #expect(mark.status == 0)
        let second = try run(["run"], cli: fake)
        #expect(second.status == 3 && second.text.contains("already running"))
        let doctor = try run(["doctor", "--json"], cli: fake)
        #expect([0, 1, 2].contains(doctor.status))

        process.terminate()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationReason == .exit && process.terminationStatus == 0)
        #expect(try records().last?.reason == "recorder_stopped")

        let written = String(decoding: try allFiles(logs), as: UTF8.self)
        #expect(written.contains("com.example.editor"), "the marked windows must have been recorded")
        for text in [written, printed, mark.text, second.text, doctor.text] { #expect(!text.contains("MARKER")) }
    }

    @Test func stopsPromptlyWhenTheCLIHangs() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let (process, _) = try start(["run"], cli: try FakeCLI(mode: "hung"))
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        try await waitFor("the start record") { !$0.isEmpty }
        let asked = SystemClock.uptimeMs()
        kill(process.processIdentifier, SIGINT)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        #expect(SystemClock.uptimeMs() - asked < 1500)
    }

    /// A copy of the program under the old name stands in for an old recorder that was started by hand.
    @Test func doesNotRunBesideTheOldRecorder() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let folder = logs.appendingPathComponent("old"), other = logs.appendingPathComponent("new")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent(OldRecorder.programName)
        try FileManager.default.copyItem(at: Self.executable, to: program)
        let (old, _) = try start(["run"], cli: try FakeCLI(), variables: ["OSREC_LOG_DIR": folder.path], program: program)
        defer { kill(old.processIdentifier, SIGKILL) }
        let listed = try #require(OldRecorder.processes())
        #expect(listed.contains { $0.pid == old.processIdentifier && $0.name == OldRecorder.programName })

        // No login item and no loaded service, so only the process can be the reason, whatever is installed on this Mac.
        let agent = LaunchAgent(folder: logs.appendingPathComponent("no-agents"), runner: ScriptedRunner { _ in .exited(113) })
        let error = #expect(throws: OldRecorderError.self) { try agent.refuseBesideOldRecorder() }
        let oldPids = listed.filter { $0.name == OldRecorder.programName }.map(\.pid)
        #expect(oldPids.contains { error == .running($0) })

        let text = try await refusalToRun(variables: ["OSREC_LOG_DIR": other.path])
        #expect(text.contains("under its old name"))
        #expect(!FileManager.default.fileExists(atPath: other.path))
    }

    /// The old login item counts even while launchd is only waiting to start it again.
    @Test func doesNotRunBesideTheOldLoginItem() async throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let agents = logs.appendingPathComponent("Library/LaunchAgents"), plist = agents.appendingPathComponent(OldRecorder.label + ".plist")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try Data("synthetic".utf8).write(to: plist)
        #expect(try await refusalToRun(home: logs).contains(plist.path))
        #expect(!FileManager.default.fileExists(atPath: logs.appendingPathComponent("Library/Logs").path))
    }

    /// What `run` prints when it refuses. Ends a recorder that does not refuse.
    func refusalToRun(home: URL? = nil, variables: [String: String] = [:]) async throws -> String {
        let (process, output) = try start(["run"], home: home, variables: variables)
        for _ in 0..<100 where process.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        let refused = !process.isRunning
        if !refused { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(refused && process.terminationStatus == 3)
        return text
    }

    /// In a temporary home folder, with every way to write the path.
    @Test(arguments: ["omnispacewm", "OmniSpaceWM/", "omnispacewm/osrec/..", OldRecorder.programName])
    func refusesTheLogFoldersOfOthers(path: String) throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let folder = logs.appendingPathComponent("Library/Logs"), fake = try FakeCLI(), files = FileManager.default
        let variables = ["OSREC_LOG_DIR": folder.path + "/" + path]
        #expect(try run(["mark"], cli: fake, home: logs, variables: variables).status == 3)
        #expect(!files.fileExists(atPath: folder.path), "nothing may be created")

        try files.createDirectory(atPath: folder.path + "/omnispacewm/osrec", withIntermediateDirectories: true)
        try files.createDirectory(atPath: folder.path + "/" + OldRecorder.programName, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path + "/" + path)
        for command in ["mark", "doctor"] {
            let result = try run([command], cli: fake, home: logs, variables: variables)
            #expect(result.status == 3 && result.text.contains("refusing to use the"))
        }
        #expect(try files.attributesOfItem(atPath: folder.path + "/" + path)[.posixPermissions] as? Int == 0o755)
    }

    @Test func usesAFolderElsewhereWithTheSharedName() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let elsewhere = logs.appendingPathComponent("omnispacewm")
        #expect(try run(["mark"], cli: try FakeCLI(), home: logs, variables: ["OSREC_LOG_DIR": elsewhere.path]).status == 0)
        #expect(FileManager.default.fileExists(atPath: elsewhere.path + "/journal.jsonl"))
    }

    @Test func findsProcessesByTheirExactName() throws {
        // macOS keeps the first 16 characters.
        let name = String(ProcessInfo.processInfo.processName.prefix(16))
        #expect(throws: OldRecorderError.self) { try OldRecorder.refuseIfRunning(name: name) }
        try OldRecorder.refuseIfRunning(name: "no-such-program")
    }

    @Test func neverReachesTheOriginalAppThroughTheEnvironment() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let fake = try FakeCLI()
        #expect(try run(["mark"], cli: fake, variables: ["OMNIWM_SOCKET": "/Synthetic/socket"]).status == 0)
        #expect(!fake.calls.isEmpty && !fake.calls.contains("inherited a socket"))
        for command in ["run", "mark", "status"] {
            let result = try run([command], variables: ["OSREC_OSCTL": "/Synthetic/omniwmctl"])
            #expect(result.status == 3 && result.text.contains("original OmniWM"))
        }
    }

    /// In a process of its own, because it changes the environment.
    @Test func childrenGetTheSocketOnlyWhenTold() async {
        await #expect(processExitsWith: .success) {
            setenv("OMNIWM_SOCKET", "/Synthetic/socket", 1)
            let arguments = ["-c", "[ \"$OMNIWM_SOCKET\" = /Synthetic/socket ]"], runner = ChildProcessRunner()
            let told = runner.run("/bin/sh", arguments, passesSocket: true, timeoutMs: 10_000, cancel: nil).end
            let streamed = runner.stream("/bin/sh", arguments, passesSocket: true, startTimeoutMs: 10_000, cancel: Cancellation()) { _ in true }
            let untold = runner.run("/bin/sh", arguments, timeoutMs: 10_000, cancel: nil).end
            exit(told == .exited(0) && streamed == .exited(0) && untold == .exited(1) ? 0 : 1)
        }
    }

    @Test func marksWithEverythingStopped() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let result = try run(["mark"], cli: try FakeCLI(mode: "down"))
        #expect(result.status == 0 && result.text.contains("OmniSpaceWM windows"))
        let mark = try records().first
        #expect(mark?.kind == .mark && mark?.missing?.contains("windows") == true)
    }

    @Test func marksWithinASecondWhenTheCLIHangs() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let started = SystemClock.uptimeMs()
        let result = try run(["mark"], cli: try FakeCLI(mode: "hung"))
        #expect(SystemClock.uptimeMs() - started < 1000)
        #expect(result.status == 0 && result.text.contains("missing"))
    }

    /// Without `OSREC_LOG_DIR`, in a temporary home folder that also holds recordings of the old recorder.
    @Test func usesTheNewLogFolderAndLeavesTheOldOneAlone() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        let files = FileManager.default, folder = logs.appendingPathComponent("Library/Logs")
        let old = folder.appendingPathComponent(OldRecorder.programName), journal = old.appendingPathComponent("journal.jsonl")
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("old recording\n".utf8).write(to: journal)
        let date = Date(timeIntervalSince1970: 1_000_000)
        for path in [journal.path, old.path] { try files.setAttributes([.modificationDate: date, .posixPermissions: 0o755], ofItemAtPath: path) }

        // Read first: only if the temporary home is really used may anything be written.
        let fake = try FakeCLI(), new = folder.appendingPathComponent("omnispacewm/osrec").path
        let before = try run(["status"], cli: fake, home: logs)
        try #require(before.text.contains(new + "/journal.jsonl") && before.text.contains("LaunchAgent:      not installed"))
        #expect(!files.fileExists(atPath: folder.appendingPathComponent("omnispacewm").path))
        #expect(try run(["mark"], cli: fake, home: logs).status == 0)
        #expect(try run(["doctor"], cli: fake, home: logs).text.contains("Markers: 1"))
        #expect(files.fileExists(atPath: new + "/journal.jsonl"))

        #expect(try String(contentsOf: journal, encoding: .utf8) == "old recording\n")
        #expect(try files.contentsOfDirectory(atPath: old.path) == ["journal.jsonl"])
        for path in [journal.path, old.path] {
            let attributes = try files.attributesOfItem(atPath: path)
            #expect(attributes[.modificationDate] as? Date == date && attributes[.posixPermissions] as? Int == 0o755)
        }
    }

    @Test func helpAndUsageErrors() throws {
        defer { try? FileManager.default.removeItem(at: logs) }
        for arguments in [["--help"], ["mark", "--help"]] {
            let result = try run(arguments)
            #expect(result.status == 0 && result.text.contains("Usage:"))
        }
        for arguments in [[], ["nonsense"], ["mark", "--source"], ["doctor", "--hours", "0"], ["doctor", "--hours"], ["status", "extra"]] {
            #expect(try run(arguments).status == 3)
        }
        #expect(try run(["doctor"]).status == 2, "an empty journal is insufficient data")
        #expect(!FileManager.default.fileExists(atPath: logs.path), "reading must not create the folder")
    }
}

@Suite struct MarkerAndStatusTests {
    @Test func marksWithNoEvidenceAtAll() throws {
        let journal = MemoryJournal()
        let nothing = Snapshotter(locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10), windowServer: FixedWindowServer(result: nil), conditions: FixedConditions())
        let result = try Marker.mark(source: "hot\nkey" + String(repeating: "x", count: 100), snapshots: nothing, journal: journal)
        #expect(!result.snapshotAvailable && result.missing.count == 4)
        #expect(journal.kinds == [.mark] && journal.records[0].source?.count == 64 && journal.records[0].source?.hasPrefix("hotkey") == true)
    }

    @Test func marksWithCoreGraphicsOnly() throws {
        let journal = MemoryJournal()
        let partial = Snapshotter(locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10), windowServer: FixedWindowServer.synthetic,
                                  conditions: FixedConditions(), recordsUnmanagedWindows: true, bundleId: { "com.example.\($0)" })
        let result = try Marker.mark(source: nil, snapshots: partial, journal: journal)
        #expect(result.snapshotAvailable && journal.kinds == [.mark, .snapshot])
        #expect(journal.records[1].snapshot?.windows.map(\.bundleId) == ["com.example.501"], "only ordinary windows, layer 0")
    }

    @Test(arguments: ["com.barut.OmniWM", "com.barut.OmniWM.dev"])
    func neverMarksTheWindowsOfTheOriginalApp(original: String) throws {
        var windows = try #require(FixedWindowServer.synthetic.result).windows
        var ordinary = try #require(windows.values.first { $0.pid == 501 && $0.state.layer == 0 })
        ordinary.pid = 777
        windows[7001] = ordinary
        ordinary.pid = 778
        windows[7002] = ordinary
        let snapshots = Snapshotter(locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10),
                                    windowServer: FixedWindowServer(result: WindowServerCapture(windows: windows, missionControl: false)),
                                    conditions: FixedConditions(), recordsUnmanagedWindows: true,
                                    bundleId: { $0 == 777 ? original : $0 == 778 ? nil : "com.example.\($0)" })
        #expect(snapshots.take().windows.map(\.bundleId) == ["com.example.501"], "neither its windows nor those without a known owner")

        let row = #"{"pid":%d,"windowId":%d,"isVisible":true,"app":{"bundleId":"%@"}}"#
        let rows = [String(format: row, 777, 21, original), String(format: row, 501, 22, "com.example.501"),
                    #"{"pid":502,"windowId":23,"isVisible":true}"#, String(format: row, Int(FakeCLI.pid), 24, "a name from a script")].joined(separator: ",")
        let answer = #"{"ok":true,"result":{"kind":"windows","payload":{"windows":["# + rows + "]}}}"
        let runner = ScriptedRunner(output: { answer }) { _ in .exited(0) }
        let answered = Snapshotter(locator: try FakeCLI(), client: OmniSpaceClient(runner: runner, timeoutMs: 10),
                                   windowServer: FixedWindowServer(result: nil), conditions: FixedConditions(), recordsUnmanagedWindows: true)
        #expect(answered.take().windows.map(\.windowId) == [22, 24], "also if osctl lists them. Those of OmniSpaceWM itself stay")
    }

    @Test func statusReportsWhatIsWrong() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("osrec-status-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let agent = LaunchAgent(folder: folder.appendingPathComponent("agents"), runner: ScriptedRunner { _ in .exited(1) })
        func status(_ locator: any OmniSpaceLocating, now: Int64) -> Status {
            Status.collect(directory: folder, agent: agent, locator: locator, client: OmniSpaceClient(timeoutMs: 10_000), now: now)
        }
        let stopped = status(NothingRunning(), now: 0)
        #expect(!stopped.isHealthy && stopped.text.contains("not running") && stopped.text.contains("app_not_running"))

        let lock = try RecorderLock(directory: folder)
        #expect(throws: RecorderDaemonError.self) { try RecorderLock(directory: folder) }
        _ = try Journal(directory: folder).append([Synthetic.record(Synthetic.snapshot(1000))])
        let fake = try FakeCLI()
        let running = status(fake, now: 6000)
        #expect(running.isHealthy && running.recorderPid == getpid() && running.text.contains("0.9.6+abc1234"))
        #expect(!status(fake, now: 1_000_000).isHealthy, "stale")
        withExtendedLifetime(lock) {}
    }
}
