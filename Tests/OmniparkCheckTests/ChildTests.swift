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

    private func parktest(
        _ script: String, limit: Duration, _ children: Children, _ settings: Settings, stillRuns: () -> Void = {}
    ) -> ParktestRun {
        ParktestRun(
            shell, ["-c", script], limit: limit, settings: settings, children: children, stillRuns: stillRuns
        ) { usleep(20_000) }
    }

    @Test func c3_readsTheResultOfParktest() throws {
        let settings = try settings()
        let result = parktest("echo one; exit 1", limit: .seconds(5), Children(settings), settings)
        #expect(result.run.output == "one\n" && result.run.status == 1 && result.run.ended)
        #expect(!result.wasAskedToStop && !result.stoppedLate)
    }

    @Test func c5_parktestIsAskedToStopAfterItsTime() throws {
        let settings = try settings()
        let script = "trap 'sleep 0.3; echo returned; exit 2' INT; while :; do sleep 0.05; done"
        let result = parktest(script, limit: .milliseconds(300), Children(settings), settings)
        #expect(result.wasAskedToStop && !result.stoppedLate)
        #expect(result.run.output == "returned\n" && result.run.status == 2)
    }

    /// It ends long after the time is over, and the check waits for it, whatever happens.
    @Test func c5_parktestIsNeverEndedByForceOrLeftAlone() throws {
        let settings = try settings(stops: 1)
        let children = Children(settings)
        let window = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        let script = "trap '' INT; sleep 2.8; kill -0 \(window.pid) && echo open; exit 1"
        let sources = stopOnSignals(children, signals: [SIGWINCH]) {}
        var said = 0
        let result = parktest(script, limit: .milliseconds(300), children, settings) {
            said += 1
            if said == 1 { kill(getpid(), SIGWINCH) }
        }
        #expect(result.wasAskedToStop && result.stoppedLate && result.run.ended)
        #expect(result.run.output == "open\n" && result.run.status == 1)
        // After 1 and 2 seconds, and at once for the signal.
        #expect(said == 3)
        #expect(window.waitForEnd(.seconds(5)))
        for source in sources { source.cancel() }
    }

    @Test func c5_everyFurtherCtrlCGetsAnAnswer() throws {
        let settings = try settings(stops: 100)
        let children = Children(settings)
        let sources = stopOnSignals(children, signals: [SIGURG]) {}
        var said = 0
        var looks = 0
        let result = ParktestRun(
            shell, ["-c", "trap '' INT; sleep 2; exit 2"], limit: .seconds(20), settings: settings, children: children,
            stillRuns: { said += 1 }
        ) {
            usleep(20_000)
            looks += 1
            if [10, 30, 50].contains(looks) { kill(getpid(), SIGURG) }
        }
        #expect(said == 2 && result.run.status == 2 && !result.stoppedLate)
        for source in sources { source.cancel() }
    }

    /// The test windows stay open until `parktest` has returned them.
    @Test func c5_ctrlCWaitsForParktestBeforeItClosesTheWindows() throws {
        let settings = try settings()
        let children = Children(settings)
        let window = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        let script = "trap 'sleep 0.4; kill -0 \(window.pid) && echo open; exit 2' INT; echo ready; while :; do sleep 0.05; done"
        let sources = stopOnSignals(children, signals: [SIGUSR1]) {}
        var looks = 0
        let result = ParktestRun(shell, ["-c", script], limit: .seconds(20), settings: settings, children: children, stillRuns: {}) {
            usleep(20_000)
            looks += 1
            if looks == 25 { kill(getpid(), SIGUSR1) }
        }
        #expect(result.run.output == "ready\nopen\n" && result.run.status == 2)
        #expect(!result.wasAskedToStop && !result.stoppedLate)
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

    /// Someone started it in another window for the crash test, so it gets no request from this command.
    @Test func c5_ctrlCWaitsForAParktestThatWasStartedByHand() throws {
        let children = Children(try settings())
        let window = try children.start(URL(filePath: "/bin/sleep"), ["30"])
        let parktest = try Process.run(URL(filePath: "/bin/sleep"), arguments: ["30"])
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
            let end = ContinuousClock.now + .seconds(5)
            while said.withLock(\.self) < count, ContinuousClock.now < end { usleep(20_000) }
        }
        #expect(said.withLock(\.self) == 2 && !window.hasEnded && !children.areStopped)
        parktest.terminate()
        #expect(ended.wait(timeout: .now() + 5) == .success)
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

    /// Runs what the shells of macOS make of the command.
    @Test(arguments: ["/bin/sh", "/bin/zsh", "/bin/bash"], ["plain", "with space", "it's $HOME (1) & more", "=~#!", "-é"])
    func thePrintedCommandCanBePasted(shell: String, name: String) throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appending(path: "parktest")
        try Data("#!/bin/sh\nprintf 'right one: %s' \"$*\"\n".utf8).write(to: program)
        #expect(chmod(program.path, 0o700) == 0)
        let process = Process()
        let pipe = Pipe()
        (process.executableURL, process.arguments) = (URL(filePath: shell), ["-c", restoreCommand(of: program)])
        process.standardOutput = pipe
        try process.run()
        let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        #expect(String(decoding: output, as: UTF8.self) == "right one: restore")
    }

    @Test func saysOnlyWhatItKnowsAboutSavedPositions() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID())").path
        let (folder, link, broken) = (root + "/omnipark", root + "/link", root + "/broken")
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer {
            chmod(folder, 0o700)
            try? FileManager.default.removeItem(atPath: root)
        }
        #expect(isSaved(at: folder + "/file") == false)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: folder)
        #expect(isSaved(at: folder + "/file") == false && isSaved(at: link + "/file") == nil)
        // As if the folder above were on a disk that is not there now.
        try FileManager.default.createSymbolicLink(atPath: broken, withDestinationPath: root + "/none")
        #expect(isSaved(at: broken + "/file") == nil && isSaved(at: broken + "/omnipark/file") == nil)
        #expect(isSaved(at: link + "/omnipark/file") == false)
        try Data().write(to: URL(filePath: folder + "/file"))
        #expect(isSaved(at: folder + "/file") == true)
        #expect(chmod(folder, 0) == 0)
        #expect(isSaved(at: folder + "/file") == nil)
    }

    @Test func aPlainPathNeedsNoQuotes() {
        #expect(restoreCommand(of: URL(filePath: "/a-b/c_d.e/parktest")) == "/a-b/c_d.e/parktest restore")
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
        #expect(Set(readDisplayStates().map(\.frame.debugDescription)).isSuperset(of: readDisplays().map(\.debugDescription)))
    }
}
