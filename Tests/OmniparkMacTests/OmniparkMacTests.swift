import CVirtualDisplay
import Dispatch
import Foundation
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
}
