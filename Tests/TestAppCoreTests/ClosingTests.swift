import Foundation
import Testing

import OmniSpaceParkSettings
import TestAppCore

@Suite struct ClosingTests {
    @Test func rule() {
        let rule = ClosingRule(parent: 500, limit: .seconds(4200))
        #expect(!rule.mustClose(currentParent: 500, elapsed: .seconds(4199)))
        #expect(rule.mustClose(currentParent: 500, elapsed: .seconds(4200)))
        #expect(rule.mustClose(currentParent: 1, elapsed: .zero))
    }

    @Test func freezingBlocksForTheWholeTime() {
        let time = ContinuousClock().measure { blockThisThread(for: .milliseconds(300), pause: .milliseconds(20)) }
        #expect(time >= .milliseconds(300))
    }

    /// With the default, and with the longest pause that the settings accept.
    @Test(arguments: [
        Setting.testAppsPauseBetweenParentChecks.definition.standard,
        Setting.testAppsPauseBetweenParentChecks.definition.range.upperBound,
    ])
    func frozenProgramClosesWhenItsStarterIsKilled(pause: Double) async throws {
        let (starter, probe) = try startProbe(limit: 30, pause: pause)
        defer { kill(probe, SIGKILL) }
        try await Task.sleep(for: .milliseconds(600))
        #expect(isRunning(probe))
        kill(starter.processIdentifier, SIGKILL)
        #expect(await ends(probe, within: .seconds(2)))
    }

    /// Otherwise an interrupted live check would leave a test application behind for 70 minutes.
    @Test func frozenProgramClosesWhenTheStarterOfItsStarterEnds() async throws {
        let input = Pipe()
        let (starter, probe) = try startProbe(limit: 30, pause: 0.25, input: input)
        defer {
            kill(probe, SIGKILL)
            starter.terminate()
        }
        try await Task.sleep(for: .milliseconds(600))
        #expect(isRunning(probe) && starter.isRunning)
        // This is what macOS does when the program that holds the other end is killed.
        try input.fileHandleForWriting.close()
        #expect(await ends(probe, within: .seconds(2)))
    }

    @Test func frozenProgramClosesAtTheTimeLimit() async throws {
        let (starter, probe) = try startProbe(limit: 1, pause: 0.25)
        defer {
            kill(probe, SIGKILL)
            starter.terminate()
        }
        #expect(isRunning(probe))
        #expect(await ends(probe, within: .seconds(3)))
    }

    /// Otherwise the test would wait for ever for its number.
    @Test func aProbeThatDoesNotStartIsNoticed() {
        #expect(throws: CocoaError.self) { try startProbe("no-such-program", limit: 1, pause: 0.25) }
    }

    /// A shell starts the probe, so that the shell can be killed without touching the test.
    private func startProbe(_ program: String = "WatchdogProbe", limit: Int, pause: Double, input: Pipe = Pipe()) throws -> (Process, pid_t) {
        let folder = Bundle(for: BundleMarker.self).bundleURL.deletingLastPathComponent()
        let starter = Process()
        let output = Pipe()
        starter.executableURL = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Scripts/start-and-wait.sh").standardizedFileURL
        starter.arguments = [folder.appending(path: program).path, "\(limit)", "\(pause)"]
        starter.standardInput = input
        starter.standardOutput = output
        try starter.run()
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        guard let probe = pid_t(line.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            starter.terminate()
            throw CocoaError(.executableNotLoadable)
        }
        return (starter, probe)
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
