import CoreGraphics
import Foundation
import Testing
@testable import OmniSpaceRecCore

/// All inputs are synthetic.
@Suite struct OmniSpaceClientTests {
    let location: OmniSpaceLocation
    let fake: FakeCLI
    init() throws {
        fake = try FakeCLI()
        location = fake.locate()!
    }

    @Test func readsAllThreeQueriesAndVersion() throws {
        let client = OmniSpaceClient(timeoutMs: 10_000)
        let windows = try client.windows(location).get()
        #expect(windows.map(\.windowId) == [11, 12, 13])
        #expect(windows[0].bundleId == "com.example.editor" && !windows[0].isHosted && windows[0].display == "display:1" && windows[0].workspace == "1")
        #expect(windows[1].isHosted && windows[1].bundleId == nil)
        #expect(windows[2].bundleId == nil && windows[2].hiddenReason == "unknown" && windows[2].frame == nil)
        #expect(try client.displays(location).get().first?.activeWorkspace == "1")
        #expect(try client.workspaces(location).get().first?.layout == "niri")
        #expect(try client.version(location).get() == OmniSpaceVersion(version: "0.9.6+abc1234", protocolVersion: 25))
        #expect(!fake.calls.joined().contains("title") && !fake.calls.joined().contains("externally-claimed"))
    }

    @Test(arguments: [("rejected", OmniSpaceFailure.rejected), ("mismatch", .protocolMismatch), ("unauthorized", .unauthorized), ("down", .transport),
                      ("invalid", .invalidArguments), ("internal", .internalError), ("crash", .crashed), ("truncated", .unreadableOutput)])
    func reportsFailuresAsFixedCodes(mode: String, expected: OmniSpaceFailure) throws {
        try fake.set(mode: mode)
        #expect(OmniSpaceClient(timeoutMs: 10_000).windows(location) == .failure(expected))
    }

    @Test func missingExecutable() {
        #expect(OmniSpaceClient(timeoutMs: 1000).windows(OmniSpaceLocation(cliPath: "/nonexistent/osctl")) == .failure(.cannotStart))
    }

    @Test func hugeOutputDoesNotDeadlock() throws {
        try fake.set(mode: "huge")
        #expect(try OmniSpaceClient(timeoutMs: 30_000).windows(location).get().count == 5000)
    }

    @Test func endlessOutputIsCutOff() {
        #expect(ChildProcessRunner().run("/usr/bin/yes", [], timeoutMs: 30_000, cancel: nil).end == .outputTooLarge)
    }

    @Test func hungCLIIsKilledAtTheTimeout() throws {
        try fake.set(mode: "hung")
        let start = SystemClock.uptimeMs()
        #expect(OmniSpaceClient(timeoutMs: 200).windows(location) == .failure(.timedOut))
        #expect(SystemClock.uptimeMs() - start < 5000)
    }

    @Test func cancellationEndsAHungCLI() throws {
        try fake.set(mode: "hung")
        let cancel = Cancellation()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { cancel.cancel() }
        #expect(OmniSpaceClient(timeoutMs: 60_000, cancel: cancel).windows(location) == .failure(.cancelled))
    }

    @Test func toleratesMissingFieldsAndUnknownValues() {
        func decode(_ windows: String) -> [WindowState]? {
            Decoding.windows(Data(#"{"ok":true,"kind":"query","new":1,"result":{"kind":"windows","payload":{"windows":\#(windows)}}}"#.utf8), appPid: nil)
        }
        let result = decode(#"[{"windowId":1,"pid":2,"hiddenReason":"brand-new","mode":7,"frame":{"x":1},"isVisible":null}, 5, {"windowId":1,"pid":3}]"#)
        #expect(result == [WindowState(windowId: 1, pid: 2, isVisible: false, hiddenReason: "brand-new")])
        #expect(decode("[]") == [])
        #expect(decode(#"[{"pid":1}]"#) == nil, "all windows unreadable is a failure, not an empty desktop")
        #expect(Decoding.windows(Data(#"{"ok":false,"result":{"payload":{"windows":[]}}}"#.utf8), appPid: nil) == nil)
        #expect(Decoding.displays(Data(#"{"ok":true,"result":{"payload":{"displays":[{"id":"1"}]}}}"#.utf8)) == nil)
    }

    @Test func splitsLinesAcrossChunksAndDropsOversizedOnes() {
        var splitter = LineSplitter(limit: 5)
        var lines: [String?] = []
        for chunk in ["ab", "c\nd", "\n123456", "789\nok\npartial"] {
            splitter.add(Data(chunk.utf8)) { lines.append($0.map { String(decoding: $0, as: UTF8.self) }) }
        }
        #expect(lines == ["abc", "d", nil, "ok"])
    }
}

@Suite struct RunningAppLocatorTests {
    /// A Mac on which these apps run, by bundle ID. The paths are invented.
    func locator(_ running: [String: Int32], environment: [String: String] = [:]) -> RunningAppLocator {
        RunningAppLocator(environment: environment) { id in
            running[id].map { [.init(url: URL(fileURLWithPath: "/Synthetic/\(id).app"), pid: $0)] } ?? []
        }
    }
    let original: [String: Int32] = ["com.barut.OmniWM": 1, "com.barut.OmniWM.dev": 2]

    @Test func usesTheCLIInsideTheApp() {
        let both = original.merging(["works.summitcode.omnispacewm": 3]) { $1 }
        #expect(locator(both).locate() == OmniSpaceLocation(
            cliPath: "/Synthetic/works.summitcode.omnispacewm.app/Contents/MacOS/osctl", bundleId: "works.summitcode.omnispacewm", pid: 3, isBundled: true))
    }

    @Test(arguments: [false, true])
    func onlyTheCLIInsideTheAppGetsTheSocket(isReplaced: Bool) throws {
        let locator = locator(["works.summitcode.omnispacewm": 3], environment: isReplaced ? ["OSREC_OSCTL": "/Synthetic/osctl"] : [:])
        let runner = ScriptedRunner { _ in .exited(2) }, cancel = Cancellation()
        _ = OmniSpaceClient(runner: runner, timeoutMs: 10).version(try #require(locator.locate()))
        SubscriptionSupervisor(locator: locator, runner: runner, cancel: cancel, uptime: { 0 }, sleep: { _ in cancel.cancel() }, log: { _ in }, post: { _ in }).run()
        _ = runner.run("/bin/launchctl", ["print"], timeoutMs: 10, cancel: nil)
        #expect(runner.socketPassed.withLock { $0 } == [!isReplaced, !isReplaced, false])
    }

    @Test func neverUsesTheOriginalApp() {
        #expect(locator(original).locate() == nil)
        #expect(locator([:]).locate() == nil)
    }

    @Test func theVariableReplacesOnlyThePath() {
        let environment = ["OSREC_OSCTL": "/Synthetic/osctl"]
        #expect(locator(["works.summitcode.omnispacewm": 3], environment: environment).locate()
            == OmniSpaceLocation(cliPath: "/Synthetic/osctl", bundleId: "works.summitcode.omnispacewm", pid: 3))
        #expect(locator(original, environment: environment).locate() == OmniSpaceLocation(cliPath: "/Synthetic/osctl"))
        #expect(locator([:], environment: ["OSREC_OSCTL": ""]).locate() == nil)
    }

    @Test func refusesTheOriginalCommandAsReplacement() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("osrec-link-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = folder.appendingPathComponent("omniwmctl"), link = folder.appendingPathComponent("osctl")
        try Data().write(to: original)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)
        for path in [original.path, link.path] {
            let refused = locator(["works.summitcode.omnispacewm": 3], environment: ["OSREC_OSCTL": path])
            #expect(refused.overridesWithOriginal && refused.locate() == nil)
        }
        #expect(!locator([:], environment: ["OSREC_OSCTL": folder.path + "/other"]).overridesWithOriginal)
    }
}

@Suite struct SessionSourceTests {
    static let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    func entry(_ id: Int, pid: Int32 = 5, layer: Int = 0, bounds: CGRect = screen, onscreen: Bool = true, owner: String = "Synthetic") -> [CFString: Any] {
        [kCGWindowNumber: id, kCGWindowOwnerPID: pid, kCGWindowLayer: layer, kCGWindowBounds: bounds.dictionaryRepresentation,
         kCGWindowIsOnscreen: onscreen, kCGWindowAlpha: 1.0, kCGWindowOwnerName: owner, kCGWindowName: "MARKER-TITLE"]
    }

    @Test func convertsFramesAndSkipsBrokenEntries() {
        let window = CGRect(x: 10, y: 20, width: 100, height: 50)
        let capture = CoreGraphicsSource.parse([entry(1, bounds: window), [kCGWindowNumber: 2]], displays: [Self.screen], mainDisplayHeight: 800) { _ in nil }
        #expect(capture.windows.keys.sorted() == [1])
        #expect(capture.windows[1]?.state.frame == Rect(x: 10, y: 730, width: 100, height: 50))
        #expect(!String(describing: capture).contains("MARKER"))
    }

    @Test(arguments: [
        (19, "com.apple.WindowManager", "", true), (18, "com.apple.WindowManager", "", true), (18, "com.apple.dock", "", true),
        (19, "com.apple.dock", "", false), (0, "com.apple.WindowManager", "", false), (18, "com.example.app", "Dock", false),
        (19, nil, "WindowManager", true), (18, nil, "Dock", true), (18, nil, "Other", false),
    ] as [(Int, String?, String, Bool)])
    func detectsMissionControl(layer: Int, bundleId: String?, owner: String, expected: Bool) {
        func shown(_ bounds: CGRect, onscreen: Bool = true) -> Bool {
            CoreGraphicsSource.parse([entry(1, layer: layer, bounds: bounds, onscreen: onscreen, owner: owner)], displays: [Self.screen],
                                     mainDisplayHeight: 800) { _ in bundleId }.missionControl
        }
        #expect(shown(Self.screen) == expected)
        #expect(!shown(CGRect(x: 0, y: 0, width: 90, height: 90)), "Stage Manager draws small surfaces at these layers")
        #expect(!shown(Self.screen, onscreen: false))
    }

    @Test func reportsTimeSinceChanges() {
        let clock = FakeClock()
        let probes = SessionConditions.Probes(locked: { true }, asleep: { nil }, arrangement: { [CGRect(x: 0, y: 0, width: clock.ms < 9000 ? 10 : 20, height: 10)] })
        let session = SessionConditions(tracksChanges: true, probes: probes, uptime: { clock.ms })
        clock.advance(6000)
        #expect(session.read(missionControl: false)
            == Conditions(screenLocked: true, displaysAsleep: nil, missionControl: false, msSinceDisplayChange: 6000, msSinceSpaceChange: 6000))
        session.noteSpaceChange()
        clock.advance(500)
        #expect(session.read(missionControl: nil).msSinceSpaceChange == 500)
        clock.advance(5000)
        #expect(session.read(missionControl: nil).msSinceDisplayChange == 0, "a changed arrangement counts even without a callback")
        #expect(SessionConditions(tracksChanges: false, probes: probes, uptime: { clock.ms }).read(missionControl: nil).msSinceDisplayChange == nil)
    }

    @Test func announcesDisplayAndSpaceChanges() {
        let inbox = RecorderInbox()
        let session = SessionConditions(tracksChanges: true, onChange: { inbox.post(.event) })
        #expect(inbox.take(waitingMs: 0) == [])
        session.noteDisplayChange()
        #expect(inbox.take(waitingMs: 0) == [.event])
        session.noteSpaceChange()
        #expect(inbox.take(waitingMs: 0) == [.event])
    }

    @Test func joinsSourcesByWindowNumber() throws {
        let snapshot = Snapshotter(locator: try FakeCLI(), client: OmniSpaceClient(timeoutMs: 10_000), windowServer: FixedWindowServer.synthetic, conditions: FixedConditions()).take()
        #expect(snapshot.unavailable == [])
        #expect(snapshot.windows.map { $0.cg != nil } == [true, false, false])
        let stopped = Snapshotter(locator: NothingRunning(), client: OmniSpaceClient(timeoutMs: 10), windowServer: FixedWindowServer(result: nil), conditions: FixedConditions()).take()
        #expect(stopped.unavailable == ["windows", "displays", "workspaces", "coreGraphics"])
    }

    /// Reads the real window server but checks nothing about its content.
    @Test func liveSourcesDoNotCrash() {
        _ = CoreGraphicsSource().capture()
        _ = SessionConditions(tracksChanges: true).read(missionControl: nil)
    }
}
