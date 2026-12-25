import CheckCore
import Dispatch
import Foundation
import OmniparkSettings
import Synchronization
import Testing

@testable import OmniparkMac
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

/// Stand-ins for `parktest`, and other small programs. The numbers are those of story S1.09.
@MainActor @Suite struct ManyWindowsTests {
    private let shell = URL(filePath: "/bin/sh")

    private func settings(stops: Double = 5) throws -> Settings {
        try Settings(json: Data(#"{ "check.parktestStops": \#(stops) }"#.utf8))
    }

    private func parktest(_ script: String, limit: Duration, _ children: Children, _ settings: Settings) -> ParktestRun {
        ParktestRun(shell, ["-c", script], limit: limit, settings: settings, children: children) { usleep(20_000) }
    }

    @Test func c3_readsTheResultOfParktest() throws {
        let settings = try settings()
        let result = parktest("echo one; exit 1", limit: .seconds(5), Children(settings), settings)
        #expect(result.run.output == "one\n" && result.run.status == 1 && result.run.ended)
        #expect(!result.wasAskedToStop && !result.isStillRunning)
    }

    @Test func c5_parktestIsAskedToStopAfterItsTime() throws {
        let settings = try settings()
        let script = "trap 'sleep 0.3; echo returned; exit 2' INT; while :; do sleep 0.05; done"
        let result = parktest(script, limit: .milliseconds(300), Children(settings), settings)
        #expect(result.wasAskedToStop && !result.isStillRunning)
        #expect(result.run.output == "returned\n" && result.run.status == 2)
    }

    @Test func c5_parktestIsNeverEndedByForce() throws {
        let settings = try settings(stops: 1)
        let children = Children(settings)
        let script = "echo $$; trap '' INT; i=0; while [ $i -lt 100 ]; do sleep 0.05; i=$((i+1)); done"
        let result = parktest(script, limit: .milliseconds(300), children, settings)
        #expect(result.isStillRunning && !result.run.ended)
        // It got its time already, and must not hold up the end again.
        let start = ContinuousClock.now
        children.stopAll()
        #expect(ContinuousClock.now - start < .milliseconds(500))
        let pid = try #require(pid_t(result.run.output.split(separator: "\n").first ?? ""))
        #expect(kill(pid, 0) == 0)
        kill(pid, SIGKILL)
    }

    /// The test windows stay open until `parktest` has returned them.
    @Test func c5_ctrlCWaitsForParktestBeforeItClosesTheWindows() throws {
        let settings = try settings()
        let children = Children(settings)
        let window = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        let script = "trap 'sleep 0.4; kill -0 \(window.pid) && echo open; exit 2' INT; echo ready; while :; do sleep 0.05; done"
        let sources = stopOnSignals(children, signals: [SIGUSR1]) {}
        var looks = 0
        let result = ParktestRun(shell, ["-c", script], limit: .seconds(20), settings: settings, children: children) {
            usleep(20_000)
            looks += 1
            if looks == 25 { kill(getpid(), SIGUSR1) }
        }
        #expect(result.run.output == "ready\nopen\n" && result.run.status == 2)
        #expect(!result.wasAskedToStop && !result.isStillRunning)
        #expect(window.waitForEnd(.seconds(5)))
        for source in sources { source.cancel() }
    }

    /// For example if the terminal is closed after Ctrl-C.
    @Test func c5_anotherSignalDoesNotEndTheCheckEarly() throws {
        let settings = try settings()
        let children = Children(settings)
        let script = "trap 'sleep 0.8; exit 2' INT; echo ready; while :; do sleep 0.05; done"
        let parktest = try children.start(shell, ["-c", script], endsItself: true)
        while parktest.output.isEmpty { usleep(20_000) }
        let hadEnded = Mutex<[Bool]>([])
        // macOS ignores these two unless a program asks for them, and no other test uses them.
        let sources = stopOnSignals(children, signals: [SIGINFO, SIGWINCH]) {
            hadEnded.withLock { $0.append(parktest.hasEnded) }
        }
        kill(getpid(), SIGINFO)
        usleep(200_000)
        kill(getpid(), SIGWINCH)
        let end = ContinuousClock.now + .seconds(5)
        while hadEnded.withLock(\.count) < 2, ContinuousClock.now < end { usleep(20_000) }
        #expect(hadEnded.withLock(\.self) == [true, true])
        for source in sources { source.cancel() }
    }

    @Test func c1_readsTheNumbersOfAllOpenedWindows() {
        let output = "opened pid=4 window=981 frame=1,2,300,200 state=normal\nother\nopened pid=4 window=982 frame=1\nopened pid=4 window=98"
        #expect(openedWindows(in: output) == [981, 982])
        #expect(openedWindows(in: "") == [])
    }

    @Test func c6_findsTheMemoryOfTheWindowSystem() {
        let output = "  1024 /usr/libexec/other\n 2048 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer\n"
        #expect(windowServerMemory(in: output) == 2_097_152)
        #expect(windowServerMemory(in: "1024 /bin/sh\n") == nil)
    }

    @Test func c3_looksForTheSavedPositionsWhereParktestPutsThem() {
        #expect(MacDesk.savedPositions == SavedFolder.standard.file)
    }
}
