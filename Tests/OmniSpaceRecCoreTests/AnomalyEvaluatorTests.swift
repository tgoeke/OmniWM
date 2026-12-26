import Foundation
import Testing
@testable import OmniSpaceRecCore

@Suite struct AnomalyEvaluatorTests {
    /// What a single snapshot shows, before the three-second rule.
    private func seen(_ windows: [WindowState], displays: [DisplayState] = Synthetic.home) -> [Anomaly] {
        var e = AnomalyEvaluator()
        let result = e.evaluate(Synthetic.snapshot(0, windows, displays: displays))
        #expect(result.status == .evaluated)
        #expect(result.confirmed.isEmpty)
        return result.pending
    }

    private func kinds(_ windows: [WindowState], displays: [DisplayState] = Synthetic.home) -> [AnomalyKind] {
        seen(windows, displays: displays).map(\.kind)
    }

    private func inconclusive(_ window: WindowState) -> Int {
        var e = AnomalyEvaluator()
        let result = e.evaluate(Synthetic.snapshot(0, [window]))
        #expect(result.pending.isEmpty)
        return result.inconclusiveWindows
    }

    private let stranded = Synthetic.window(7, Rect(x: 20_000, y: 20_000, width: 800, height: 600))

    // MARK: leaked

    @Test(arguments: ["workspace-inactive", "scratchpad"])
    func leakedNeedsMoreThanTwoPointsInBothDimensions(reason: String) {
        // Off the outer left edge of the left display, whose x starts at -2160.
        func parked(showing points: Double, height: Double = 500) -> WindowState {
            Synthetic.window(1, Rect(x: -2160 - 800 + points, y: -60 - 500 + height, width: 800, height: 500), hidden: reason)
        }
        #expect(kinds([parked(showing: 1)]) == [])
        #expect(kinds([parked(showing: 2)]) == [])
        #expect(kinds([parked(showing: 2.5)]) == [.leaked])
        #expect(kinds([parked(showing: 300, height: 2)]) == [])
        #expect(kinds([parked(showing: 300, height: 2.5)]) == [.leaked])
    }

    @Test func leakedReportsTheDisplayItCoversMost() {
        let w = Synthetic.window(1, Rect(x: -100, y: 100, width: 800, height: 600), hidden: "workspace-inactive")
        #expect(seen([w]).first?.display == "1")
    }

    /// OmniSpaceWM gives a reason only for windows that it hid, so one that it failed to hide has none.
    @Test(arguments: ["tiling", "floating"])
    func windowNeverHiddenOnAnInactiveWorkspaceIsLeaked(mode: String) {
        func w(_ frame: Rect = Rect(x: 10, y: 10, width: 800, height: 600), workspace: String = "2", onscreen: Bool = true) -> WindowState {
            Synthetic.window(1, frame, workspace: workspace, visible: false, mode: mode, onscreen: onscreen)
        }
        #expect(seen([w()]) == [Anomaly(kind: .leaked, windowId: 1, bundleId: "example.synthetic.app", workspace: "2", display: "1")])
        #expect(kinds([w(onscreen: false)]) == [] && inconclusive(w(onscreen: false)) == 0)
        #expect(kinds([w(Rect(x: 5051, y: 500, width: 800, height: 600))]) == [], "parked")
        #expect(inconclusive(w(workspace: "1")) == 1, "its workspace is shown")
        #expect(inconclusive(w(workspace: "unknown")) == 1)
    }

    @Test func hiddenWindowOffScreenInCoreGraphicsIsNotLeaked() {
        #expect(kinds([Synthetic.window(hidden: "workspace-inactive", onscreen: false)]) == [])
    }

    @Test func hiddenWindowUnknownToCoreGraphicsIsInconclusive() {
        var w = Synthetic.window(hidden: "scratchpad")
        w.cg = nil
        #expect(inconclusive(w) == 1)
    }

    @Test(arguments: ["left", "right", "bottom"])
    func parkingIsJudgedAgainstTheEdgeInsideTheDock(side: String) {
        let f = Rect(x: 0, y: 0, width: 1000, height: 800), dock = 70.0
        let display = Synthetic.display("1", f, top: 30, bottom: side == "bottom" ? dock : 0, left: side == "left" ? dock : 0,
                                        right: side == "right" ? dock : 0, active: "1")
        func parked(showing p: Double) -> WindowState {
            let frame = switch side {
            case "left": Rect(x: dock + p - 400, y: 100, width: 400, height: 300)
            case "right": Rect(x: 1000 - dock - p, y: 100, width: 400, height: 300)
            default: Rect(x: 100, y: dock + p - 300, width: 400, height: 300)
            }
            return Synthetic.window(1, frame, hidden: "workspace-inactive")
        }
        #expect(kinds([parked(showing: 1)], displays: [display]) == [])
        #expect(kinds([parked(showing: 2)], displays: [display]) == [])
        #expect(kinds([parked(showing: 3)], displays: [display]) == [.leaked])
    }

    // MARK: stranded and missing

    @Test func strandedNeedsNoDisplayOverlappedByMoreThanTwoPoints() {
        func w(_ points: Double) -> WindowState { Synthetic.window(1, Rect(x: 5052 - points, y: 1000, width: 800, height: 600), mode: "floating") }
        #expect(kinds([w(0)]) == [.stranded])
        #expect(kinds([w(2)]) == [.stranded])
        #expect(kinds([w(2.5)]) == [])
        #expect(kinds([Synthetic.window(1, Rect(x: -9000, y: -9000, width: 800, height: 600))]) == [.stranded])
    }

    @Test func windowUnderTheMenuBarOrDockIsNotStranded() {
        #expect(kinds([Synthetic.window(1, Rect(x: 10, y: 1865, width: 800, height: 20))]) == [])
    }

    @Test func tinyWindowIsInconclusive() {
        #expect(inconclusive(Synthetic.window(1, Rect(x: 10, y: 10, width: 2, height: 600))) == 1)
    }

    @Test func missingOnlyWhenOmniSpaceWMSaysVisible() {
        var w = Synthetic.window()
        w.cg = nil
        #expect(kinds([w]) == [.missing])
        w.isVisible = false
        #expect(inconclusive(w) == 1)
        w.workspace = "2"
        #expect(inconclusive(w) == 1)
    }

    // MARK: wrong display

    @Test func wrongDisplayNeedsMoreThanHalfOnAnotherDisplay() {
        // Straddles the shared edge at x = 3360 between the main and right displays.
        func w(over points: Double, mode: String = "tiling") -> WindowState {
            Synthetic.window(1, Rect(x: 3360 - 800 + points, y: 500, width: 800, height: 600), mode: mode)
        }
        #expect(kinds([w(over: 399)]) == [])
        #expect(kinds([w(over: 400)]) == [])
        #expect(kinds([w(over: 401)]) == [.wrongDisplay])
        #expect(seen([w(over: 401)]).first?.display == "4")
        #expect(kinds([w(over: 401, mode: "floating")]) == [])
    }

    @Test func windowMostlyOnNoDisplayIsNotOnTheWrongOne() {
        #expect(kinds([Synthetic.window(1, Rect(x: 5052 - 300, y: 500, width: 800, height: 600))]) == [])
    }

    @Test func wrongDisplayWorksAtNegativeCoordinates() {
        let w = Synthetic.window(1, Rect(x: -900, y: -50, width: 800, height: 600))
        #expect(seen([w]).first == Anomaly(kind: .wrongDisplay, windowId: 1, bundleId: "example.synthetic.app", workspace: "1", display: "3"))
    }

    @Test func unknownHomeModeOrSpaceIsInconclusive() {
        let elsewhere = Rect(x: -900, y: 0, width: 800, height: 600)
        #expect(inconclusive(Synthetic.window(1, elsewhere, display: "99")) == 1)
        #expect(inconclusive(Synthetic.window(1, elsewhere, mode: nil)) == 1)
        #expect(inconclusive(Synthetic.window(1, elsewhere, onscreen: false)) == 1)
    }

    @Test func homeDisplayFallsBackToTheWorkspace() {
        #expect(kinds([Synthetic.window(1, Rect(x: -900, y: 0, width: 800, height: 600), display: nil)]) == [.wrongDisplay])
    }

    @Test func windowSpanningAGapBetweenDisplaysIsNormal() {
        let a = Synthetic.display("1", Rect(x: 0, y: 0, width: 1000, height: 1000), active: "1")
        let b = Synthetic.display("2", Rect(x: 1200, y: 0, width: 1000, height: 1000), active: "6")
        #expect(kinds([Synthetic.window(1, Rect(x: 700, y: 100, width: 800, height: 600))], displays: [a, b]) == [])
        // Entirely inside the gap.
        #expect(kinds([Synthetic.window(1, Rect(x: 1010, y: 100, width: 180, height: 600))], displays: [a, b]) == [.stranded])
    }

    // MARK: uncovered display

    @Test(arguments: [nil, ""])
    func displayWithoutActiveWorkspaceIsUncovered(active: String?) {
        var displays = Synthetic.home
        displays[2].activeWorkspace = active
        #expect(seen([], displays: displays) == [Anomaly(kind: .uncoveredDisplay, display: "3")])
    }

    // MARK: normal states

    @Test func fourDisplayFixtureHasNoAnomaly() throws {
        let s = try JSONDecoder().decode(Snapshot.self, from: Synthetic.fixture("four-display-snapshot.json"))
        #expect(s.displays.count == 4)
        var e = AnomalyEvaluator()
        #expect(e.evaluate(s) == Evaluation(status: .evaluated))
    }

    @Test func parkingAtEitherOuterEdgeIsNormal() {
        for y in stride(from: -60.0, through: 3000, by: 300) {
            let left = Rect(x: -2160 - 1600 + 1, y: y, width: 1600, height: 1000)
            let right = Rect(x: 5052 - 1, y: y, width: 1600, height: 1000)
            #expect(kinds([Synthetic.window(1, left, hidden: "workspace-inactive"), Synthetic.window(2, right, hidden: "scratchpad")]) == [])
        }
    }

    @Test func partlyVisibleNiriColumnsAreNormal() {
        let partly = Synthetic.window(1, Rect(x: 3360 - 900, y: 10, width: 1600, height: 1800))
        let vertical = Synthetic.window(2, Rect(x: -2150, y: 3000, width: 2140, height: 1800), workspace: "8", display: "3")
        #expect(kinds([partly, vertical]) == [])
    }

    @Test(arguments: ["layout-transient", "tab-inactive"])
    func transientReasonsAreNormalWhereverTheWindowIs(reason: String) {
        #expect(inconclusive(Synthetic.window(hidden: reason)) == 0)
    }

    @Test func unknownHiddenReasonIsInconclusive() {
        #expect(inconclusive(Synthetic.window(hidden: "some-future-reason")) == 1)
    }

    @Test func minimizedWindowIsInconclusiveNotAnomalous() {
        #expect(inconclusive(Synthetic.window(visible: false, onscreen: false)) == 1)
    }

    @Test func fullscreenHostedAndHiddenAppsAreNeverJudged() {
        var fullscreen = stranded, hosted = stranded, hiddenApp = stranded
        fullscreen.layoutReason = "native-fullscreen"
        hosted.isHosted = true
        hiddenApp.isAppHidden = true
        for w in [fullscreen, hosted, hiddenApp] { #expect(inconclusive(w) == 0) }
        #expect(kinds([stranded]) == [.stranded])
    }

    // MARK: timing

    private func run(_ times: [Int64], gone: Set<Int64> = []) -> [Evaluation] {
        var e = AnomalyEvaluator()
        return times.map { e.evaluate(Synthetic.snapshot($0, gone.contains($0) ? [] : [stranded])) }
    }

    @Test func confirmsAtThreeSecondsAndOnlyOnce() {
        let results = run([0, 2999, 3000, 4000, 70_000])
        #expect(results.map(\.confirmed.count) == [0, 0, 1, 0, 0])
        #expect(results.map(\.pending.count) == [1, 1, 0, 0, 0])
    }

    @Test func gapOverThreeAndAHalfSecondsStartsAgain() {
        #expect(run([0, 3500]).last?.confirmed.count == 1)
        #expect(run([0, 3501]).last?.confirmed.count == 0)
        #expect(run([0, 3501, 6500]).last?.confirmed.count == 0)
        #expect(run([0, 3501, 6501]).last?.confirmed.count == 1)
    }

    @Test func disappearingRestartsTheClock() {
        let results = run([0, 1000, 2000, 3000, 5000, 6000], gone: [2000])
        #expect(results.map(\.confirmed.count) == [0, 0, 0, 0, 0, 1])
    }

    @Test func aNewOccurrenceIsReportedAgain() {
        #expect(run([0, 3000, 4000, 5000, 8000], gone: [4000]).map(\.confirmed.count) == [0, 1, 0, 0, 1])
    }

    @Test func slightlyOutOfOrderSnapshotsAreTolerated() {
        #expect(run([0, 2000, 1900, 3000]).last?.confirmed.count == 1)
        #expect(run([10_000, 0, 3000]).map(\.confirmed.count) == [0, 0, 1])
    }

    @Test func resetForgetsEverything() {
        var e = AnomalyEvaluator()
        for t: Int64 in [0, 3000] { _ = e.evaluate(Synthetic.snapshot(t, [stranded])) }
        #expect(e.active.map { e.firstSeen($0) } == [0])
        e.reset()
        #expect(e.active.isEmpty)
        #expect(e.evaluate(Synthetic.snapshot(3500, [stranded])).pending.count == 1)
    }

    @Test func leakMovingBetweenDisplaysIsOneOccurrence() {
        var e = AnomalyEvaluator()
        let xs: [Double] = [100, -900, 100, 100]
        let results = xs.enumerated().map { i, x in
            e.evaluate(Synthetic.snapshot(Int64(i) * 1500, [Synthetic.window(1, Rect(x: x, y: 0, width: 800, height: 600), hidden: "scratchpad")]))
        }
        #expect(results.map(\.confirmed.count) == [0, 0, 1, 0])
    }

    // MARK: suppression

    @Test(arguments: [
        (Conditions(screenLocked: true), "screen_locked"),
        (Conditions(displaysAsleep: true), "displays_asleep"),
        (Conditions(missionControl: true), "mission_control"),
        (Conditions(msSinceDisplayChange: 4999), "display_change"),
        (Conditions(msSinceSpaceChange: 1999), "space_change"),
    ])
    func suppressionClearsPending(conditions: Conditions, reason: String) {
        var e = AnomalyEvaluator()
        _ = e.evaluate(Synthetic.snapshot(0, [stranded]))
        #expect(e.evaluate(Synthetic.snapshot(1500, [stranded], conditions: conditions)) == Evaluation(status: .suppressed(reason)))
        #expect(e.evaluate(Synthetic.snapshot(3000, [stranded])).confirmed.isEmpty)
        #expect(e.evaluate(Synthetic.snapshot(6000, [stranded])).confirmed.count == 1)
    }

    @Test(arguments: [Conditions(msSinceDisplayChange: 5000), Conditions(msSinceSpaceChange: 2000), Conditions()])
    func evaluatesOnceSettledOrUnknown(conditions: Conditions) {
        var e = AnomalyEvaluator()
        #expect(e.evaluate(Synthetic.snapshot(0, [stranded], conditions: conditions)).pending.count == 1)
    }

    @Test(arguments: ["windows", "displays", "workspaces", "coreGraphics"])
    func failedSourceIsInconclusiveAndDoesNotCountAsObservation(source: String) {
        var e = AnomalyEvaluator()
        _ = e.evaluate(Synthetic.snapshot(0, [stranded]))
        let failed = e.evaluate(Synthetic.snapshot(1500, [], unavailable: [source]))
        #expect(failed.status == .inconclusive("unavailable_\(source)"))
        #expect(failed.pending.count == 1)
        var later = e
        #expect(e.evaluate(Synthetic.snapshot(3000, [stranded])).confirmed.count == 1)
        #expect(later.evaluate(Synthetic.snapshot(4000, [stranded])).confirmed.isEmpty)
    }

    @Test func noDisplaysIsInconclusive() {
        var e = AnomalyEvaluator()
        #expect(e.evaluate(Synthetic.snapshot(0, [stranded], displays: [])).status == .inconclusive("no_displays"))
    }
}
