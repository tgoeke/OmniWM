import Foundation
import Testing

import TestAppCore

@Suite struct ClosingTests {
    @Test func rule() {
        let rule = ClosingRule(parent: 500, limit: .seconds(4200))
        #expect(!rule.mustClose(currentParent: 500, elapsed: .seconds(4199)))
        #expect(rule.mustClose(currentParent: 500, elapsed: .seconds(4200)))
        #expect(rule.mustClose(currentParent: 1, elapsed: .zero))
    }

    @Test func freezingBlocksForTheWholeTime() {
        let time = ContinuousClock().measure { blockThisThread(for: .milliseconds(300)) }
        #expect(time >= .milliseconds(300))
    }

    @Test func frozenProgramClosesWhenItsStarterIsKilled() async throws {
        let (starter, probe) = try startProbe(limit: 30)
        defer { kill(probe, SIGKILL) }
        try await Task.sleep(for: .milliseconds(600))
        #expect(isRunning(probe))
        kill(starter.processIdentifier, SIGKILL)
        #expect(await ends(probe, within: .seconds(2)))
    }

    @Test func frozenProgramClosesAtTheTimeLimit() async throws {
        let (starter, probe) = try startProbe(limit: 1)
        defer {
            kill(probe, SIGKILL)
            starter.terminate()
        }
        #expect(isRunning(probe))
        #expect(await ends(probe, within: .seconds(3)))
    }

    /// A shell starts the probe, so that the shell can be killed without touching the test.
    private func startProbe(limit: Int) throws -> (Process, pid_t) {
        let folder = Bundle(for: BundleMarker.self).bundleURL.deletingLastPathComponent()
        let starter = Process()
        let output = Pipe()
        starter.executableURL = URL(filePath: "/bin/sh")
        starter.arguments = ["-c", "\"$0\" \"$1\" & wait", folder.appending(path: "WatchdogProbe").path, "\(limit)"]
        starter.standardOutput = output
        try starter.run()
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        return (starter, try #require(pid_t(line.trimmingCharacters(in: .whitespacesAndNewlines))))
    }

    private func isRunning(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

    private func ends(_ pid: pid_t, within limit: Duration) async -> Bool {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end {
            if !isRunning(pid) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return !isRunning(pid)
    }
}

private final class BundleMarker {}
