import CVirtualDisplay
import Dispatch
import Foundation
import TestAppCore
import Testing

@testable import OmniparkMac

/// None of these creates a display.
@Suite struct OmniparkMacTests {
    @Test func thisMacOSHasThePrivateParts() {
        #expect(CVirtualDisplayMissingParts() == [])
        #expect(canNumberAccessibilityWindows)
    }

    @Test func aLockIsHeldOnceAndFreedWithItsFile() throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID()).lock").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        // The file alone, as a crash leaves it, does not count.
        let other = open(path, O_CREAT | O_RDWR, 0o600)
        #expect(flock(other, LOCK_EX | LOCK_NB) == 0)
        #expect(FileLock(path: path).result == .busy)
        close(other)
        #expect(FileLock(path: path).result == .taken)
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

    private func start(_ script: String) throws -> TestAppProcess {
        try TestAppProcess(URL(filePath: "/bin/sh"), ["-c", script])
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

    @Test func tellsANormalEndFromAnother() async throws {
        for (script, end) in [("exit 0", true), ("exit 3", false), ("kill -SEGV $$", false)] {
            let program = try start(script)
            #expect(try await wait { program.status.end != nil })
            #expect((program.status.end == .normal) == end)
        }
        #expect(throws: (any Error).self) { try TestAppProcess(URL(filePath: "/no/such/program"), []) }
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
