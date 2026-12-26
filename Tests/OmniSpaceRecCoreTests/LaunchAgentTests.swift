import Foundation
import Synchronization
import Testing
@testable import OmniSpaceRecCore

/// Uses a temporary folder and a scripted launchctl. The real LaunchAgents folder is never touched.
@Suite struct LaunchAgentTests {
    /// Behaves like launchctl for one service.
    final class FakeLaunchd: Sendable {
        let loaded = Mutex(false)
        let refuses = Mutex<String?>(nil)
        var runner: ScriptedRunner {
            ScriptedRunner { [self] arguments in
                if refuses.withLock({ $0 }) == arguments[0] { return .exited(5) }
                return loaded.withLock {
                    switch arguments[0] {
                    case "print": return .exited($0 ? 0 : 113)
                    case "bootstrap": $0 = true
                    case "bootout": $0 = false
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
        #expect(agent.state == .installed && launchd.loaded.withLock { $0 })
        let content = try PropertyListSerialization.propertyList(from: Data(contentsOf: agent.plist), format: nil) as? [String: Any]
        #expect(content?["Label"] as? String == "works.summitcode.omnispacewm.osrec")
        #expect(content?["ProgramArguments"] as? [String] == [executable, "run"])
        try agent.install(executable: executable)
        #expect(try agent.uninstall())
        #expect(agent.state == .notInstalled && !launchd.loaded.withLock { $0 })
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
}
