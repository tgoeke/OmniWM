import CheckCore
import Dispatch
import Foundation
import OmniparkSettings
import Testing

@testable import omnipark_check

/// Uses small programs without a window.
@Suite struct ChildTests {
    private let shell = URL(filePath: "/bin/sh")

    private func run(_ script: String, limit: Duration = .seconds(5)) -> Run {
        Run(shell, ["-c", script], limit: limit, children: Children(Settings()))
    }

    @Test func readsBothOutputsAndTheStatus() {
        let result = run("echo one; echo two >&2; exit 3")
        #expect(result.output == "one\ntwo\n")
        #expect(result.status == 3)
        #expect(result.ended)
    }

    /// Not those of the file, which can have been changed since this program read it.
    @Test func getsTheSettings() throws {
        let settings = try Settings(json: Data(#"{ "rescue.request": 0.3 }"#.utf8))
        for (settings, text) in [(settings, #"{"rescue.request":0.3}"#), (Settings(), "{}")] {
            let children = Children(settings)
            let result = Run(shell, ["-c", "echo \"$OMNIPARK_SETTINGS\""], limit: .seconds(5), children: children)
            #expect(result.output == text + "\n")
        }
    }

    @Test func readsMoreThanAPipeHolds() {
        #expect(run("head -c 300000 /dev/zero | tr '\\0' x").output.count == 300_000)
    }

    /// Another program can still hold the output after this one has ended.
    @Test func saysIfTheOutputIsNotComplete() throws {
        let settings = try Settings(json: Data(#"{ "check.lastOutput": 0.1 }"#.utf8))
        let result = Run(
            shell, ["-c", "echo one; (sleep 1; echo two) & exit 0"], limit: .seconds(5), children: Children(settings))
        #expect(result.ended && result.output == "one\n" && !result.outputIsComplete)
        #expect(run("echo one").outputIsComplete)
    }

    /// `compare` keeps the saved positions then.
    @Test func noticesOutputThatCouldNotBeWritten() throws {
        let pipe = Pipe()
        #expect(show("one", on: pipe.fileHandleForWriting))
        #expect(pipe.fileHandleForReading.availableData == Data("one\n".utf8))
        #expect(!show("two", on: try #require(FileHandle(forReadingAtPath: "/dev/null"))))
    }

    /// macOS keeps closed windows in its list, and only this tells them from lost ones.
    @Test func thisMacOSSaysWhichWindowsAreOpen() {
        #expect(isOrderedIn(0) == false)
    }

    @Test func measuresTheTime() {
        #expect((0.2...3).contains(run("sleep 0.2").seconds))
    }

    @Test func stopsAProgramThatNeverEnds() {
        let result = run("echo started; trap '' TERM INT; while :; do sleep 0.05; done", limit: .milliseconds(400))
        #expect(!result.ended)
        #expect(result.status == 128 + SIGKILL)
        #expect(result.output == "started\n")
        #expect((0.4...3).contains(result.seconds))
    }

    @Test func aProgramThatCrashesHasAnotherStatus() {
        #expect(run("kill -SEGV $$").status == 128 + SIGSEGV)
        #expect(Run(URL(filePath: "/no/such/program"), [], limit: .seconds(1), children: Children(Settings())).status == 127)
    }

    @Test func aSignalStopsEveryChild() throws {
        let children = Children(Settings())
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
        let children = Children(Settings())
        let child = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        children.stopAll()
        #expect(child.hasEnded)
        #expect(try children.start(shell, ["-c", "true"]).waitForEnd(.seconds(5)))
    }
}
