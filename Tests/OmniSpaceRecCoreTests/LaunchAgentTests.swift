import Foundation
import Synchronization
import Testing
@testable import OmniSpaceRecCore

/// Uses a temporary folder and a scripted launchctl. The real LaunchAgents folder is never touched.
@Suite struct LaunchAgentTests {
    /// Behaves like launchctl.
    final class FakeLaunchd: Sendable {
        let loaded = Mutex<Set<String>>([])
        let refuses = Mutex<String?>(nil)
        /// What the loaded job runs, as `launchctl print` shows it.
        let program = Mutex("/Synthetic/osrec")
        let arguments = Mutex(["/Synthetic/osrec", "run"])
        func description() -> String {
            "gui/501/x = {\n\tactive count = 1\n\tpath = /Synthetic/x.plist\n\tstate = running\n\n\tprogram = \(program.withLock { $0 })\n\targuments = {\n"
                + arguments.withLock { $0 }.map { "\t\t\($0)\n" }.joined() + "\t}\n\n\tinherited environment = {\n\t}\n}\n"
        }
        var runner: ScriptedRunner {
            ScriptedRunner(output: { [self] in description() }) { [self] arguments in
                if refuses.withLock({ $0 }) == arguments[0] { return .exited(5) }
                let label = (arguments.last! as NSString).lastPathComponent.replacingOccurrences(of: ".plist", with: "")
                return loaded.withLock {
                    switch arguments[0] {
                    case "print": return .exited($0.contains(label) ? 0 : 113)
                    case "bootstrap": $0.insert(label)
                    case "bootout": $0.remove(label)
                    default: return .exited(64)
                    }
                    return .exited(0)
                }
            }
        }
    }

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("osrec-agent-\(UUID().uuidString)")
    let launchd = FakeLaunchd()
    let agent: LaunchAgent
    let executable: String

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        executable = folder.appendingPathComponent("osrec").path
        try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: executable))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable)
        agent = LaunchAgent(folder: folder.appendingPathComponent("LaunchAgents"), runner: launchd.runner, userID: 501) {}
    }

    @Test func installsUpdatesAndUninstalls() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try agent.install(executable: executable)
        #expect(agent.state == .installed && launchd.loaded.withLock { $0 == [LaunchAgent.label] })
        let content = try PropertyListSerialization.propertyList(from: Data(contentsOf: agent.plist), format: nil) as? [String: Any]
        #expect(content?["Label"] as? String == "works.summitcode.omnispacewm.osrec")
        #expect(content?["ProgramArguments"] as? [String] == [executable, "run"])
        try agent.install(executable: executable)
        #expect(try agent.uninstall())
        #expect(agent.state == .notInstalled && launchd.loaded.withLock { $0.isEmpty })
        #expect(try !agent.uninstall())
    }

    @Test func leavesForeignFilesAlone() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: agent.folder, withIntermediateDirectories: true)
        let foreign = Data("not ours".utf8)
        try foreign.write(to: agent.plist)
        #expect(throws: LaunchAgentError.self) { try agent.install(executable: executable) }
        #expect(throws: LaunchAgentError.self) { try agent.uninstall() }
        #expect(try Data(contentsOf: agent.plist) == foreign)

        try FileManager.default.removeItem(at: agent.plist)
        try FileManager.default.createSymbolicLink(at: agent.plist, withDestinationURL: folder.appendingPathComponent("elsewhere"))
        #expect(agent.state == .foreign)
    }

    @Test(arguments: [LaunchAgent.label, OldRecorder.label])
    func ownsAFileOnlyIfLaunchdRunsItsProgram(label: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = (label as NSString).pathExtension, path = "/Synthetic/" + name, plist = agent.folder.appendingPathComponent(label + ".plist")
        try FileManager.default.createDirectory(at: agent.folder, withIntermediateDirectories: true)
        for (program, isOwn) in [(nil, true), (path, true), ("/Synthetic/other", false), (7, false)] as [(Any?, Bool)] {
            var content: [String: Any] = ["Label": label, "ProgramArguments": [path, "run"]]
            content["Program"] = program
            try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0).write(to: plist)
            #expect((LaunchAgent.program(in: plist, label: label, name: name) == path) == isOwn)
        }
        guard label == LaunchAgent.label else { return }
        let foreign = try Data(contentsOf: plist)
        launchd.loaded.withLock { $0 = [label] }
        #expect(throws: LaunchAgentError.foreignPlist(plist.path)) { try agent.install(executable: executable) }
        #expect(throws: LaunchAgentError.foreignPlist(plist.path)) { try agent.uninstall() }
        #expect(try Data(contentsOf: plist) == foreign && launchd.loaded.withLock { $0 == [label] })
    }

    /// It was loaded from a file elsewhere, so there is none in the login item's place.
    @Test(arguments: [("/Synthetic/other", ["/Synthetic/osrec", "run"]), ("/Synthetic/osrec", ["/Synthetic/osrec", "run", "more"]), ("", [])])
    func neverStopsALoadedJobOfSomethingElse(program: String, arguments: [String]) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        launchd.loaded.withLock { $0 = [LaunchAgent.label] }
        launchd.program.withLock { $0 = program }
        launchd.arguments.withLock { $0 = arguments }
        let error = LaunchAgentError.foreignJob(service: "gui/501/" + LaunchAgent.label)
        #expect(throws: error) { try agent.uninstall() }
        #expect(throws: error) { try agent.install(executable: executable) }
        #expect(agent.state == .notInstalled && launchd.loaded.withLock { $0 == [LaunchAgent.label] })

        launchd.program.withLock { $0 = "/Synthetic/osrec" }
        launchd.arguments.withLock { $0 = ["/Synthetic/osrec", "run"] }
        #expect(try agent.uninstall())
        #expect(launchd.loaded.withLock { $0.isEmpty })
    }

    @Test func undoesAFailedInstall() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        launchd.refuses.withLock { $0 = "bootstrap" }
        #expect(throws: LaunchAgentError.launchctl(action: "bootstrap", status: 5)) { try agent.install(executable: executable) }
        #expect(agent.state == .notInstalled)
        #expect(throws: LaunchAgentError.notExecutable("/nonexistent/osrec")) { try agent.install(executable: "/nonexistent/osrec") }
    }

    @Test func keepsThePlistWhenTheAgentWillNotStop() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try agent.install(executable: executable)
        launchd.refuses.withLock { $0 = "bootout" }
        #expect(throws: LaunchAgentError.launchctl(action: "bootout", status: 5)) { try agent.uninstall() }
        #expect(agent.state == .installed)
    }

    @Test func uninstallKeepsThePlistWithoutAClearAnswer() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try agent.install(executable: executable)
        launchd.refuses.withLock { $0 = "print" }
        #expect(throws: LaunchAgentError.unclear) { try agent.uninstall() }
        #expect(agent.state == .installed)
    }

    // MARK: - The old recorder

    static let oldLabel = OldRecorder.label

    /// Writes the old login item, and a program that removes that file, as the real old program does.
    func installOldRecorder(program: String?) throws -> URL {
        let plist = agent.folder.appendingPathComponent(Self.oldLabel + ".plist")
        try FileManager.default.createDirectory(at: agent.folder, withIntermediateDirectories: true)
        let path = program ?? "/nonexistent/" + OldRecorder.programName
        try PropertyListSerialization.data(fromPropertyList: ["Label": Self.oldLabel, "ProgramArguments": [path, "run"]], format: .xml, options: 0).write(to: plist)
        if program != nil {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data("#!/bin/sh\n[ \"$1\" = uninstall ] && rm '\(plist.path)'\n".utf8).write(to: URL(fileURLWithPath: path))
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        }
        return plist
    }

    /// Why the installation was refused. Checks that nothing was installed.
    func refusal(_ agent: LaunchAgent? = nil) throws -> OldRecorderError? {
        do { try (agent ?? self.agent).install(executable: executable) } catch let error as OldRecorderError {
            #expect(self.agent.state == .notInstalled && launchd.loaded.withLock { !$0.contains(LaunchAgent.label) }, "nothing may be installed")
            return error
        }
        return nil
    }

    func shell(_ command: String) -> ProcessEnd { ChildProcessRunner().run("/bin/sh", ["-c", command], timeoutMs: 10_000, cancel: nil).end }

    @Test func refusesBesideTheOldRecorderAndShowsHowToRemoveIt() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("it's here/" + OldRecorder.programName).path
        let plist = try installOldRecorder(program: program)
        launchd.loaded.withLock { $0 = [Self.oldLabel] }
        let before = try Data(contentsOf: plist)
        guard case .installed(let command)? = try refusal() else { return #expect(Bool(false), "not refused") }
        #expect(OldRecorderError.installed(removal: command).description.contains("\n  \(command)\n"))
        #expect(try Data(contentsOf: plist) == before && launchd.loaded.withLock { $0 == [Self.oldLabel] }, "the old one is left alone")

        #expect(shell(command) == .exited(0))
        #expect(!FileManager.default.fileExists(atPath: plist.path))
        #expect(FileManager.default.fileExists(atPath: program), "it can still read the old recordings")
        launchd.loaded.withLock { $0 = [] }
        try agent.install(executable: executable)
        #expect(agent.state == .installed)
    }

    @Test func showsManualStepsWhenTheOldProgramIsGone() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let plist = try installOldRecorder(program: nil), bootout = "launchctl bootout gui/501/\(Self.oldLabel)"
        launchd.loaded.withLock { $0 = [Self.oldLabel] }
        #expect(try refusal() == .installed(removal: "\(bootout) && rm '\(plist.path)'"))

        launchd.loaded.withLock { $0 = [] }
        #expect(try refusal() == .installed(removal: "rm '\(plist.path)'"))
        #expect(shell("rm '\(plist.path)'") == .exited(0))

        launchd.loaded.withLock { $0 = [Self.oldLabel] }
        #expect(try refusal() == .installed(removal: bootout), "loaded, but its file is gone")
        launchd.loaded.withLock { $0 = [] }
        try agent.install(executable: executable)
    }

    @Test(arguments: [false, true])
    func neverSuggestsDeletingAFileThatTheOldRecorderDidNotWrite(isLoaded: Bool) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let plist = agent.folder.appendingPathComponent(Self.oldLabel + ".plist")
        try FileManager.default.createDirectory(at: agent.folder, withIntermediateDirectories: true)
        launchd.loaded.withLock { $0 = isLoaded ? [Self.oldLabel] : [] }
        try Data("changed by hand".utf8).write(to: plist)
        let error = try #require(try refusal())
        #expect(error == .unknownFile(plist.path, stop: isLoaded ? "launchctl bootout gui/501/\(Self.oldLabel)" : nil))
        #expect(error.description.contains(plist.path) && !error.description.contains("rm "))
        #expect(error.description.contains("bootout") == isLoaded)

        try FileManager.default.removeItem(at: plist)
        try FileManager.default.createSymbolicLink(at: plist, withDestinationURL: folder.appendingPathComponent("elsewhere"))
        #expect(try refusal() == error)
    }

    @Test func refusesWithoutAClearAnswer() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        launchd.refuses.withLock { $0 = "print" }
        #expect(try refusal() == .unclear("launchctl"))
        for end in [ProcessEnd.timedOut, .exited(112), .signaled, .failedToStart] {
            let agent = LaunchAgent(folder: agent.folder, runner: ScriptedRunner { _ in end }, userID: 501) {}
            #expect(try refusal(agent) == .unclear("launchctl"))
        }
    }

    @Test func refusesWhileTheOldRecorderRunsWithoutALoginItem() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let agent = LaunchAgent(folder: agent.folder, runner: launchd.runner, userID: 501) { throw OldRecorderError.running(42) }
        #expect(try refusal(agent) == .running(42))
    }
}
