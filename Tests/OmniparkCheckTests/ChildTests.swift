import CheckCore
import Dispatch
import Foundation
import Testing

@testable import omnipark_check

/// Uses small programs without a window.
@Suite struct ChildTests {
    private let shell = URL(filePath: "/bin/sh")

    private func run(_ script: String, limit: Double = 5) -> Run {
        Run(shell, ["-c", script], limit: limit, children: Children())
    }

    @Test func readsBothOutputsAndTheStatus() {
        let result = run("echo one; echo two >&2; exit 3")
        #expect(result.output == "one\ntwo\n")
        #expect(result.status == 3)
        #expect(result.ended)
    }

    @Test func readsMoreThanAPipeHolds() {
        #expect(run("head -c 300000 /dev/zero | tr '\\0' x").output.count == 300_000)
    }

    @Test func measuresTheTime() {
        #expect((0.2...3).contains(run("sleep 0.2").seconds))
    }

    @Test func stopsAProgramThatNeverEnds() {
        let result = run("echo started; trap '' TERM INT; while :; do sleep 0.05; done", limit: 0.4)
        #expect(!result.ended)
        #expect(result.status == 128 + SIGKILL)
        #expect(result.output == "started\n")
        #expect((0.4...3).contains(result.seconds))
    }

    @Test func aProgramThatCrashesHasAnotherStatus() {
        #expect(run("kill -SEGV $$").status == 128 + SIGSEGV)
        #expect(Run(URL(filePath: "/no/such/program"), [], limit: 1, children: Children()).status == 127)
    }

    @Test func aSignalStopsEveryChild() throws {
        let children = Children()
        let first = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        let second = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        let ended = DispatchSemaphore(value: 0)
        let sources = stopOnSignals(children, signals: [SIGUSR2]) { ended.signal() }
        kill(getpid(), SIGUSR2)
        #expect(ended.wait(timeout: .now() + 5) == .success)
        #expect(first.hasEnded)
        #expect(second.hasEnded)
        #expect(throws: Children.Stopped.self) { try children.start(shell, ["-c", "true"]) }
        for source in sources { source.cancel() }
    }

    @Test func moreCanBeStartedAfterClosingAll() throws {
        let children = Children()
        let child = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        children.stopAll()
        #expect(child.hasEnded)
        #expect(try children.start(shell, ["-c", "true"]).waitForEnd(5))
    }
}
