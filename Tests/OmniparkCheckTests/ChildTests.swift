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
@MainActor @Suite final class ManyWindowsTests {
    private let shell = URL(filePath: "/bin/sh")
    /// The scripts and the tests wait for files in it, and not for a time, which a slow Mac could need for itself.
    private let folder = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID())")
    private var ready: String { folder.path + "/ready" }
    private var done: String { folder.path + "/done" }
    /// The script says that it ignores or handles Ctrl-C from now on.
    private var sayReady: String { ": > '\(ready)'" }
    private var waitUntilDone: String { "while [ ! -e '\(done)' ]; do sleep 0.02; done" }

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private var isReady: Bool { FileManager.default.fileExists(atPath: ready) }
    private func finish() { FileManager.default.createFile(atPath: done, contents: nil) }

    /// The limit only ends a test that would wait for ever.
    private func wait(until isDone: () -> Bool) -> Bool {
        let end = ContinuousClock.now + .seconds(60)
        while !isDone() {
            guard ContinuousClock.now < end else { return false }
            usleep(20_000)
        }
        return true
    }

    private func settings(stops: Double = 5) throws -> Settings {
        try Settings(json: Data(#"{ "check.parktestStops": \#(stops) }"#.utf8))
    }

    private func parktest(
        _ script: String, limit: Duration, _ children: Children, _ settings: Settings, stillRuns: () -> Void = {},
        look: () -> Void = {}
    ) -> ParktestRun {
        ParktestRun(
            shell, ["-c", script], limit: limit, settings: settings, children: children, stillRuns: stillRuns
        ) {
            look()
            usleep(20_000)
        }
    }

    @Test func c3_readsTheResultOfParktest() throws {
        let settings = try settings()
        let result = parktest("echo one; exit 1", limit: .seconds(5), Children(settings), settings)
        #expect(result.run.output == "one\n" && result.run.status == 1 && result.run.ended)
        #expect(!result.wasAskedToStop && !result.stoppedLate)
    }

    @Test func c5_parktestIsAskedToStopAfterItsTime() throws {
        let settings = try settings()
        let script = "trap 'echo returned; exit 2' INT; \(sayReady); while :; do sleep 0.05; done"
        let result = parktest(script, limit: .seconds(1), Children(settings), settings, look: { _ = wait { isReady } })
        #expect(result.wasAskedToStop && !result.stoppedLate)
        #expect(result.run.output == "returned\n" && result.run.status == 2)
    }

    /// It ends long after the time is over, and the check waits for it, whatever happens.
    @Test func c5_parktestIsNeverEndedByForceOrLeftAlone() throws {
        let settings = try settings(stops: 1)
        let children = Children(settings)
        let window = try children.start(URL(filePath: "/bin/sleep"), ["600"])
        let script = "trap '' INT; \(sayReady); \(waitUntilDone); kill -0 \(window.pid) && echo open; exit 1"
        let sources = stopOnSignals(children, signals: [SIGWINCH]) {}
        /// How many signals had arrived at each answer.
        var answers: [Int] = []
        let result = parktest(script, limit: .seconds(1), children, settings) {
            answers.append(children.signalCount)
            if answers.count == 1 { kill(getpid(), SIGWINCH) }
            if answers.count == 3 { finish() }
        } look: {
            _ = wait { isReady }
        }
        #expect(result.wasAskedToStop && result.stoppedLate && result.run.ended)
        #expect(result.run.output == "open\n")
        #expect(result.run.status == 1)
        // After a second, for the signal, and after another second. A slow Mac can give more before the end.
        #expect(answers.prefix(3) == [0, 1, 1])
        #expect(window.waitForEnd(.seconds(60)))
        for source in sources { source.cancel() }
    }

    @Test func c5_everyFurtherCtrlCGetsAnAnswer() throws {
        let settings = try settings(stops: 30)
        let children = Children(settings)
        let sources = stopOnSignals(children, signals: [SIGURG]) {}
        var said = 0
        var sent = 0
        /// How often the check looked since it last had something to do. An answer too many would come then.
        var quietLooks = 0
        let result = parktest(
            "trap '' INT; \(sayReady); \(waitUntilDone); exit 2", limit: .seconds(100), children, settings,
            stillRuns: { said += 1 }
        ) {
            // The first signal gets no answer of its own, and stops the children. Each further one gets one.
            let isAnswered = sent == 0 ? isReady : children.areStopped && said >= sent - 1
            quietLooks = isAnswered ? quietLooks + 1 : 0
            guard quietLooks == 10 else { return }
            quietLooks = 0
            if sent == 3 { return finish() }
            sent += 1
            kill(getpid(), SIGURG)
        }
        #expect(said == 2)
        #expect(result.run.status == 2)
        #expect(!result.stoppedLate && !result.wasAskedToStop)
        for source in sources { source.cancel() }
    }

    /// The test windows stay open until `parktest` has returned them.
    @Test func c5_ctrlCWaitsForParktestBeforeItClosesTheWindows() throws {
        let settings = try settings()
        let children = Children(settings)
        let window = try children.start(URL(filePath: "/bin/sleep"), ["600"])
        let script = "trap 'sleep 0.4; kill -0 \(window.pid) && echo open; exit 2' INT; \(sayReady); while :; do sleep 0.05; done"
        let sources = stopOnSignals(children, signals: [SIGUSR1]) {}
        var wasSent = false
        let result = parktest(script, limit: .seconds(100), children, settings, look: {
            guard isReady, !wasSent else { return }
            wasSent = true
            kill(getpid(), SIGUSR1)
        })
        #expect(result.run.output == "open\n")
        #expect(result.run.status == 2)
        #expect(!result.wasAskedToStop)
        #expect(window.waitForEnd(.seconds(60)))
        for source in sources { source.cancel() }
    }

    /// For example if the terminal is closed after Ctrl-C.
    @Test func c5_anotherSignalDoesNotEndTheCheckEarly() throws {
        let settings = try settings()
        let children = Children(settings)
        let script = "trap '\(waitUntilDone.replacing("'", with: "\"")); exit 2' INT; \(sayReady); while :; do sleep 0.05; done"
        let parktest = try children.start(shell, ["-c", script], endsItself: true)
        #expect(wait { isReady })
        let hadEnded = Mutex<[Bool]>([])
        // macOS ignores these two unless a program asks for them, and the tests here run one at a time.
        let sources = stopOnSignals(children, signals: [SIGINFO, SIGWINCH]) {
            hadEnded.withLock { $0.append(parktest.hasEnded) }
        }
        kill(getpid(), SIGINFO)
        #expect(wait { children.areStopped })
        kill(getpid(), SIGWINCH)
        #expect(wait { children.signalCount == 2 })
        // Time for an end that comes too early.
        usleep(200_000)
        #expect(hadEnded.withLock(\.self) == [] && !parktest.hasEnded)
        finish()
        #expect(wait { hadEnded.withLock(\.count) == 2 })
        #expect(hadEnded.withLock(\.self) == [true, true])
        for source in sources { source.cancel() }
    }

    /// Someone started it in another window for the crash test, so it gets no request from this command.
    @Test func c5_ctrlCWaitsForAParktestThatWasStartedByHand() throws {
        let children = Children(try settings())
        let window = try children.start(URL(filePath: "/bin/sleep"), ["600"])
        let parktest = try Process.run(URL(filePath: "/bin/sleep"), arguments: ["600"])
        defer { parktest.terminate() }
        let said = Mutex(0)
        let ended = DispatchSemaphore(value: 0)
        let pid = parktest.processIdentifier
        let sources = stopOnSignals(
            children, signals: [SIGIO],
            waitFirst: {
                waitForOthers(
                    children, pause: .milliseconds(20),
                    running: { (processes(named: "sleep") ?? []).intersection([pid, window.pid]) },
                    stillRuns: { said.withLock { $0 += 1 } })
            }
        ) { ended.signal() }
        for count in 1...2 {
            kill(getpid(), SIGIO)
            #expect(wait { said.withLock(\.self) >= count })
        }
        #expect(said.withLock(\.self) == 2 && !window.hasEnded && !children.areStopped)
        parktest.terminate()
        #expect(ended.wait(timeout: .now() + 60) == .success)
        #expect(window.hasEnded)
        for source in sources { source.cancel() }
    }

    @Test func c1_readsTheNumbersOfAllOpenedWindows() {
        let output = "opened pid=4 window=981 frame=1,2,300,200 state=normal\nother\nopened pid=4 window=982 frame=1\nopened pid=4 window=98"
        #expect(openedWindows(in: output) == [981, 982])
        #expect(openedWindows(in: "") == [])
    }

    @Test func c1_noPlaceIsTooLargeForATestWindow() {
        #expect(frameOption(CGRect(x: -10.4, y: 20.5, width: 300, height: 200)) == "-10,21,300,200")
        #expect(frameOption(CGRect(x: 1e20, y: -CGFloat.infinity, width: 300, height: 200)) == "1e+20,-inf,300,200")
    }

    @Test func c6_findsTheMemoryOfTheWindowSystem() {
        let output = "  1024 /usr/libexec/other\n 2048 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer\n"
        #expect(windowServerMemory(in: output) == 2_097_152)
        #expect(windowServerMemory(in: "1024 /bin/sh\n") == nil)
    }

    @Test func c3_looksForTheSavedPositionsWhereParktestPutsThem() {
        #expect(MacDesk.savedPositions == SavedFolder.standard.file)
        #expect(MacDesk.logFolder == LogFolder.standard.path)
    }

    @Test func c4_seesWhetherAProgramRuns() throws {
        #expect(processes(named: "probe\(UInt32.random(in: 0...UInt32.max))") == [])
        let children = Children(Settings())
        let pids = try (0..<2).map { _ in try children.start(URL(filePath: "/bin/sleep"), ["30"]).pid }
        #expect(processes(named: "sleep")?.isSuperset(of: pids) == true)
        children.stopAll()
        #expect(processes(named: "sleep")?.isDisjoint(with: pids) == true)
    }

    @Test func c3_findsTheProgramThatStartedAnother() throws {
        #expect(parent(of: getpid()) == getppid())
        let children = Children(Settings())
        #expect(parent(of: try children.start(URL(filePath: "/bin/sleep"), ["30"]).pid) == getpid())
        children.stopAll()
    }

    @Test func c5_readsTheDisplaysThatParktestReads() {
        // Without a display, nothing would be compared.
        #expect(!readDisplayStates().isEmpty)
        #expect(Set(readDisplayStates().map(\.frame.debugDescription)).isSuperset(of: readDisplays().map(\.debugDescription)))
    }
}
