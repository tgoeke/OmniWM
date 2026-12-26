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
        var runner: ScriptedRunner {
            ScriptedRunner { [self] arguments in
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
        agent = LaunchAgent(folder: folder.appendingPathComponent("LaunchAgents"), runner: launchd.runner, userID: 501)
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

    /// The commands that a refused installation shows.
    func refusal() throws -> [String] {
        do { try agent.install(executable: executable) } catch let LaunchAgentError.oldRecorderInstalled(removal) {
            let text = LaunchAgentError.oldRecorderInstalled(removal: removal).description
            #expect(removal.allSatisfy(text.contains) && text.contains("Nothing was installed"))
            #expect(agent.state == .notInstalled && launchd.loaded.withLock { !$0.contains(LaunchAgent.label) }, "nothing may be installed")
            return removal
        }
        Issue.record("the installation was not refused")
        return []
    }

    @Test func refusesBesideTheOldRecorderAndShowsHowToRemoveIt() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("it's here/" + OldRecorder.programName).path
        let plist = try installOldRecorder(program: program)
        launchd.loaded.withLock { $0 = [Self.oldLabel] }
        let before = try Data(contentsOf: plist)
        let commands = try refusal()
        #expect(commands.count == 1 && commands[0].contains(" uninstall && rm "))
        #expect(try Data(contentsOf: plist) == before && launchd.loaded.withLock { $0 == [Self.oldLabel] }, "the old one is left alone")

        #expect(ChildProcessRunner().run("/bin/sh", ["-c", commands[0]], timeoutMs: 10_000, cancel: nil).end == .exited(0))
        #expect(!FileManager.default.fileExists(atPath: program))
        launchd.loaded.withLock { $0 = [] }
        try agent.install(executable: executable)
        #expect(agent.state == .installed)
    }

    @Test func showsManualStepsWhenTheOldProgramIsGone() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let plist = try installOldRecorder(program: nil)
        launchd.loaded.withLock { $0 = [Self.oldLabel] }
        #expect(try refusal() == ["launchctl bootout gui/501/\(Self.oldLabel)", "rm '\(plist.path)'"])

        launchd.loaded.withLock { $0 = [] }
        let commands = try refusal()
        #expect(commands == ["rm '\(plist.path)'"])
        #expect(ChildProcessRunner().run("/bin/sh", ["-c", commands[0]], timeoutMs: 10_000, cancel: nil).end == .exited(0))
        try agent.install(executable: executable)
    }

    @Test func refusesWhileTheOldRecorderRunsWithoutItsFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        launchd.loaded.withLock { $0 = [Self.oldLabel] }
        #expect(try refusal() == ["launchctl bootout gui/501/\(Self.oldLabel)"])
    }

    @Test func refusesWhateverIsInPlaceOfTheOldLoginItem() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let plist = agent.folder.appendingPathComponent(Self.oldLabel + ".plist")
        try FileManager.default.createDirectory(at: agent.folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: plist, withDestinationURL: folder.appendingPathComponent("elsewhere"))
        #expect(try refusal() == ["rm '\(plist.path)'"])
    }
}
