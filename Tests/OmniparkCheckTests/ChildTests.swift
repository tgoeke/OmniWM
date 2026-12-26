import CheckCore
import CoreGraphics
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
    /// These end by themselves after half a minute or more, so that a mistake in the program holds up no test for ever.
    private var waitUntilDone: String {
        "i=0; while [ ! -e '\(done)' ]; do i=$((i+1)); [ $i -gt 1500 ] && echo 'gave up' && break; sleep 0.02; done"
    }
    private let waitForCtrlC = "i=0; while [ $i -lt 1500 ]; do i=$((i+1)); sleep 0.02; done; echo 'no Ctrl-C'; exit 9"

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private var isReady: Bool { FileManager.default.fileExists(atPath: ready) }
    private func finish() { FileManager.default.createFile(atPath: done, contents: nil) }

    /// The limit only ends a test that would wait for ever.
    private func wait(until isDone: () -> Bool) -> Bool {
        let end = ContinuousClock.now + .seconds(30)
        while !isDone() {
            guard ContinuousClock.now < end else { return false }
            usleep(20_000)
        }
        return true
    }

    private struct Step {
        let name: String
        /// The number of answers after this step, and not one more.
        let answers: Int
        var isDone: () -> Bool = { true }
        let act: () -> Void
    }

    /// The clock stands still except where a step moves it, so an answer to anything else has no other cause.
    private var time = ContinuousClock.now
    private var answers = 0

    /// Runs a script that ignores Ctrl-C, takes the steps while the check waits for it, and lets it end.
    private func parktest(_ script: String, _ children: Children, _ settings: Settings, steps: [Step]) -> ParktestRun {
        var left = steps[...]
        var current: Step?
        var looks = 0
        /// In a row, with everything as it should be. An answer too many would come then.
        var quietLooks = 0
        return ParktestRun(
            shell, ["-c", "trap '' INT; \(sayReady); \(waitUntilDone); \(script)"], limit: .seconds(600), settings: settings,
            children: children, now: { self.time }, stillRuns: { self.answers += 1 }
        ) {
            usleep(20_000)
            let isRight = current.map { answers == $0.answers && $0.isDone() } ?? isReady
            quietLooks = isRight ? quietLooks + 1 : 0
            looks += 1
            if looks == 1000 {
                Issue.record("\(current?.name ?? "The start"): \(answers) answers, expected \(current?.answers ?? 0)")
                left = []
            }
            guard quietLooks == 10 || looks == 1000 else { return }
            (looks, quietLooks) = (0, 0)
            guard let next = left.popFirst() else { return finish() }
            current = next
            next.act()
        }
    }

    private func settings(stops: Double = 5) throws -> Settings {
        try Settings(json: Data(#"{ "check.parktestStops": \#(stops) }"#.utf8))
    }

    private func parktest(
        _ script: String, limit: Duration, _ children: Children, _ settings: Settings, look: () -> Void = {}
    ) -> ParktestRun {
        ParktestRun(
            shell, ["-c", script], limit: limit, settings: settings, children: children, now: { self.time },
            stillRuns: { self.answers += 1 }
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
        let script = "trap 'echo returned; exit 2' INT; \(sayReady); \(waitForCtrlC)"
        let start = time
        let result = parktest(script, limit: .seconds(600), Children(settings), settings) {
            if isReady { time = start + .seconds(600) }
        }
        #expect(result.wasAskedToStop && !result.stoppedLate && answers == 0)
        #expect(result.run.output == "returned\n" && result.run.status == 2)
    }

    /// It ends long after the time is over, and the check waits for it, whatever happens.
    @Test func c5_parktestIsNeverEndedByForceOrLeftAlone() throws {
        let settings = try settings(stops: 300)
        let children = Children(settings)
        let window = try children.start(URL(filePath: "/bin/sleep"), ["600"])
        defer { children.stopAll() }
        let sources = stopOnSignals(children, signals: [SIGWINCH]) {}
        let result = parktest("kill -0 \(window.pid) && echo open; exit 1", children, settings, steps: [
            Step(name: "The time is over", answers: 0) { self.time += .seconds(600) },
            Step(name: "It does not stop in time", answers: 1) { self.time += .seconds(300) },
            Step(name: "Ctrl-C", answers: 2) { kill(getpid(), SIGWINCH) },
            Step(name: "It still does not stop", answers: 3) { self.time += .seconds(300) },
        ])
        #expect(result.wasAskedToStop && result.stoppedLate && result.run.ended)
        #expect(result.run.output == "open\n" && result.run.status == 1)
        #expect(window.waitForEnd(.seconds(30)))
        for source in sources { source.cancel() }
    }

    @Test func c5_everyFurtherCtrlCGetsAnAnswer() throws {
        let settings = try settings()
        let children = Children(settings)
        let sources = stopOnSignals(children, signals: [SIGURG]) {}
        let press = { _ = kill(getpid(), SIGURG) }
        let result = parktest("exit 2", children, settings, steps: [
            Step(name: "The first Ctrl-C", answers: 0, isDone: { children.areStopped }, act: press),
            Step(name: "The second Ctrl-C", answers: 1, act: press),
            Step(name: "The third Ctrl-C", answers: 2, act: press),
        ])
        #expect(result.run.output == "" && result.run.status == 2)
        #expect(!result.stoppedLate && !result.wasAskedToStop)
        for source in sources { source.cancel() }
    }

    /// The test windows stay open until `parktest` has returned them.
    @Test func c5_ctrlCWaitsForParktestBeforeItClosesTheWindows() throws {
        let settings = try settings()
        let children = Children(settings)
        let window = try children.start(URL(filePath: "/bin/sleep"), ["600"])
        defer { children.stopAll() }
        let script = "trap 'sleep 0.4; kill -0 \(window.pid) && echo open; exit 2' INT; \(sayReady); \(waitForCtrlC)"
        let sources = stopOnSignals(children, signals: [SIGUSR1]) {}
        var wasSent = false
        let result = parktest(script, limit: .seconds(600), children, settings) {
            guard isReady, !wasSent else { return }
            wasSent = true
            kill(getpid(), SIGUSR1)
        }
        #expect(result.run.output == "open\n")
        #expect(result.run.status == 2)
        #expect(!result.wasAskedToStop)
        #expect(window.waitForEnd(.seconds(30)))
        for source in sources { source.cancel() }
    }

    /// For example if the terminal is closed after Ctrl-C.
    @Test func c5_anotherSignalDoesNotEndTheCheckEarly() throws {
        let settings = try settings()
        let children = Children(settings)
        // A script in its own file, because `trap` needs quotes, too.
        let handler = folder.path + "/handler"
        try waitUntilDone.write(toFile: handler, atomically: true, encoding: .utf8)
        let script = "trap '. \(handler); exit 2' INT; \(sayReady); \(waitForCtrlC)"
        let parktest = try children.start(shell, ["-c", script], endsItself: true)
        #expect(wait { isReady })
        /// Each stop, when it begins and when it has ended.
        let stops = Mutex<[String]>([])
        // macOS ignores these two unless a program asks for them, and the tests here run one at a time.
        let sources = stopOnSignals(
            children, signals: [SIGINFO, SIGWINCH], waitFirst: { stops.withLock { $0.append("begins") } }
        ) {
            stops.withLock { $0.append(parktest.hasEnded ? "ends" : "ends too early") }
        }
        kill(getpid(), SIGINFO)
        #expect(wait { children.areStopped })
        kill(getpid(), SIGWINCH)
        #expect(wait { children.signalCount == 2 })
        // Time for a second stop that does not wait for the first one.
        usleep(500_000)
        #expect(stops.withLock(\.self) == ["begins"] && !parktest.hasEnded)
        finish()
        #expect(wait { stops.withLock(\.count) >= 4 })
        #expect(stops.withLock(\.self) == ["begins", "ends", "begins", "ends"])
        #expect(parktest.hasEnded && parktest.output == "" && parktest.status == 2)
        for source in sources { source.cancel() }
    }

    /// Someone started it in another window for the crash test, so it gets no request from this command.
    @Test func c5_ctrlCWaitsForAParktestThatWasStartedByHand() throws {
        let children = Children(try settings())
        let window = try children.start(URL(filePath: "/bin/sleep"), ["600"])
        defer { children.stopAll() }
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
        #expect(ended.wait(timeout: .now() + 30) == .success)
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
        var (active, connected): (UInt32, UInt32) = (0, 0)
        #expect(CGGetActiveDisplayList(0, nil, &active) == .success)
        #expect(CGGetOnlineDisplayList(0, nil, &connected) == .success)
        // Without an active display, nothing would be compared.
        #expect(active > 0)
        let (frames, states) = (readDisplays(), readDisplayStates())
        #expect(frames.count == Int(active) && states.count == Int(connected))
        #expect(Set(states.map(\.frame.debugDescription)).isSuperset(of: frames.map(\.debugDescription)))
    }
}
