import CoreGraphics
import Testing
@testable import OmniparkCore

private let sliver = CGRect(x: 5051, y: 0, width: 1600, height: 1000)
private let visible = CGRect(x: 100, y: 100, width: 800, height: 600)

private func facts(_ frame: CGRect, id: UInt32? = 1, pid: Int32 = 10) -> WindowFacts {
    WindowFacts(windowID: id, pid: pid, app: "App", frame: frame)
}

@Suite struct GatherActionTests {
    private func action(_ w: WindowFacts, all: Bool = false) -> GatherRules.Action {
        GatherRules.action(for: w, usable: Desk.all, parking: Desk.parking, all: all)
    }

    @Test func onlyStrandedWindowsMoveByDefault() {
        #expect(action(facts(sliver)) == .move)
        #expect(action(facts(CGRect(x: 5068, y: 1977, width: 800, height: 600))) == .move)
        #expect(action(facts(visible)) == .leave)
        #expect(action(facts(visible), all: true) == .move)
    }

    @Test(arguments: [true, false]) func skipsApplyEvenToStrandedWindows(all: Bool) {
        var w = facts(sliver)
        w.isMinimized = true
        #expect(action(w, all: all) == .skip(.minimized))
        w.isAppHidden = true
        #expect(action(w, all: all) == .skip(.hidden))
        w = facts(sliver)
        w.isFullscreen = true
        #expect(action(w, all: all) == .skip(.fullscreen))
    }

    @Test func unusualWindows() {
        var w = facts(sliver)
        w.kind = .closable
        #expect(action(w) == .move)
        w.frame = visible
        #expect(action(w, all: true) == .leave)
    }

    @Test func borderlessWindowsAreRescuedButHelpersAreNot() {
        var w = facts(sliver)
        w.kind = .other
        #expect(action(w) == .move)
        w.isOrdinaryLevel = false
        #expect(action(w) == .leave)
        w.isOrdinaryLevel = true
        w.frame.size = CGSize(width: 99, height: 1000)
        #expect(action(w) == .leave)
        w.frame = visible
        #expect(action(w, all: true) == .leave)
        w.frame = sliver
        w.isMinimized = true
        #expect(action(w) == .skip(.minimized))
    }

    /// OmniWM parks at the edge of the usable area, so beside a visible Dock more than the grip overlaps the display.
    @Test func aWindowBehindASideDockIsStranded() {
        let w = facts(Desk.behindDock)
        #expect(GatherRules.action(for: w, usable: Desk.all, parking: nil, all: false) == .leave)
        #expect(GatherRules.action(for: w, usable: Desk.withSideDock, parking: nil, all: false) == .move)
    }
}

@Suite struct UnlistedTests {
    private func window(_ id: UInt32, _ bounds: CGRect, pid: Int32 = 10, onScreen: Bool = false) -> ServerWindow {
        ServerWindow(id: id, pid: pid, owner: "App", bounds: bounds, isOnScreen: onScreen)
    }

    private func unlisted(_ server: [ServerWindow], listed: [WindowFacts] = [], regular: Set<Int32> = [10, 11],
                          unanswered: Set<Int32> = [], ignoring: Set<Int32> = [], usable: [CGRect] = Desk.all) -> [UInt32] {
        GatherRules.unlisted(server: server, listed: listed, regular: regular, unanswered: unanswered, ignoringPIDs: ignoring,
                             usable: usable, parking: nil).map(\.id)
    }

    /// A menu bar application's own helpers are not reported, unless it did not answer and so could not list its windows.
    @Test func menuBarAppsCountOnlyIfTheyDidNotAnswer() {
        #expect(unlisted([window(1, sliver)], regular: []) == [])
        #expect(unlisted([window(1, sliver)], regular: [], unanswered: [10]) == [1])
    }

    @Test func aWindowBehindASideDockIsReported() {
        #expect(unlisted([window(1, Desk.behindDock)]) == [])
        #expect(unlisted([window(1, Desk.behindDock)], usable: Desk.withSideDock) == [1])
    }

    @Test func reportsOnlyLargeStrandedOnes() {
        let tiny = CGRect(x: 9000, y: 9000, width: 50, height: 500)
        #expect(unlisted([window(1, sliver), window(2, visible), window(3, tiny)]) == [1])
    }

    @Test func ignoresListedWindowsAndHiddenApps() {
        #expect(unlisted([window(1, sliver)], listed: [facts(sliver)]) == [])
        #expect(unlisted([window(1, sliver)], ignoring: [10]) == [])
    }

    @Test func unselectedTabsFollowTheirWindow() {
        let listed = [facts(sliver, id: 1)]
        #expect(unlisted([window(2, sliver)], listed: listed) == [])
        #expect(unlisted([window(2, sliver, onScreen: true)], listed: listed) == [2])
        #expect(unlisted([window(2, sliver, pid: 11)], listed: listed) == [2])
    }
}

@Suite struct PlacementTests {
    private let area = CGRect(x: 0, y: 30, width: 3360, height: 1800)

    @Test func keepsSizeAndStaysInside() {
        for index in 0..<500 {
            for size in [CGSize(width: 800, height: 600), CGSize(width: 3300, height: 1790), CGSize(width: 3360, height: 1800)] {
                let r = GatherRules.placement(size: size, index: index, area: area)
                #expect(r.size == size)
                #expect(area.contains(r))
            }
        }
    }

    @Test func shrinksOnlyTheSideThatIsTooLarge() {
        let r = GatherRules.placement(size: CGSize(width: 1000, height: 3000), index: 0, area: area)
        #expect(r.size == CGSize(width: 1000, height: 1800))
        #expect(area.contains(r))
    }

    @Test func neighborsAreOffset() {
        let frames = (0..<20).map { GatherRules.placement(size: CGSize(width: 800, height: 600), index: $0, area: area).origin }
        for (a, b) in zip(frames, frames.dropFirst()) { #expect(a != b) }
        #expect(frames[1].x - frames[0].x == 28 && frames[1].y - frames[0].y == 28)
    }

    @Test func destinationIsTheMainDisplay() {
        #expect(GatherRules.destination(physical: [Desk.lg, Desk.pa]) == 1)
        // The parking display is main, so no physical display is at the origin.
        #expect(GatherRules.destination(physical: [Desk.lg, Desk.typeC]) == 1)
        #expect(GatherRules.destination(physical: []) == nil)
    }

    @Test func aVirtualMainDisplayIsAvoided() {
        #expect(GatherRules.destination(physical: [Desk.pa, Desk.lg, Desk.u32], virtual: [0]) == 2)
        #expect(GatherRules.destination(physical: [Desk.lg, Desk.pa], virtual: [0]) == 1)
        #expect(GatherRules.destination(physical: [Desk.pa], virtual: [0]) == 0) // nothing else to use
    }
}

@Suite struct GatherReportTests {
    @Test func cleanRun() {
        var report = GatherReport()
        #expect(report.exitStatus == 0)
        report.moved = ["Slack", "Notes", "Slack"]
        report.strandedCount = 3
        report.skipped = [.minimized: 2, .fullscreen: 1]
        #expect(report.exitStatus == 0)
        #expect(report.lines[0] == "Moved 3 windows: Notes (1), Slack (2).")
        #expect(report.lines[1] == "Left alone: 2 minimized, 1 fullscreen.")
        #expect(report.lines.last!.contains("other Spaces may not be reported"))
    }

    @Test func dryRunReportsStrandedWindowsAsStillThere() {
        var report = GatherReport()
        report.isDryRun = true
        report.moved = ["Slack"]
        #expect(report.exitStatus == 0) // --all, with nothing stranded
        report.strandedCount = 1
        #expect(report.exitStatus == 1)
        #expect(report.lines[0] == "Would move 1 window: Slack (1).")
    }

    @Test func anythingLeftBehindIsAFailure() {
        for path in [\GatherReport.failed, \.unseen, \.blocked] {
            var report = GatherReport()
            report[keyPath: path] = ["Slack"]
            #expect(report.exitStatus == 1)
            #expect(report.lines.joined().contains("Slack"))
            #expect(!report.lines.joined().contains("within reach"))
        }
    }

    @Test func aHungAppIsNamedButIsNotAFailureByItself() {
        var report = GatherReport()
        report.unresponsive = ["Teams", "Teams"]
        #expect(report.exitStatus == 0)
        #expect(report.lines.contains("Not responding, so not checked fully: Teams."))
        #expect(!report.lines.joined().contains("within reach"))
    }

    @Test func unseenWindowsMentionSpaces() {
        var report = GatherReport()
        report.unseen = ["Slack"]
        #expect(report.lines.joined().contains("another Space"))
    }

    @Test func strandedWindowsOfAppsThatDidNotAnswerFail() {
        func run(unresponsive: Set<Int32>) -> GatherReport {
            var report = GatherReport()
            report.record(unlisted: [ServerWindow(id: 1, pid: 10, owner: "Menu", bounds: sliver, isOnScreen: true)], unresponsive: unresponsive)
            return report
        }
        #expect(run(unresponsive: [10]).blocked == ["Menu"] && run(unresponsive: [10]).exitStatus == 1)
        #expect(run(unresponsive: []).unseen == ["Menu"] && run(unresponsive: []).exitStatus == 1)
    }

    private func record(_ moves: [GatherReport.Move]) -> GatherReport {
        var report = GatherReport()
        report.record(moves, area: Desk.pa, usable: Desk.withSideDock, parking: nil)
        return report
    }

    @Test func aSlowAppKeepsItsResultsAndIsNotCalledHung() {
        let done = GatherReport.Move(app: "Slack", isStranded: false, attempt: .arrived, frame: visible)
        let late = GatherReport.Move(app: "Slack", isStranded: false, attempt: nil, frame: visible)
        let notReached = GatherReport.Move(app: "Slack", isStranded: false, attempt: nil, frame: CGRect(x: 3500, y: 0, width: 800, height: 600))
        var report = record([done, late])
        #expect(report.moved.count == 2 && report.exitStatus == 0)
        #expect(report.unresponsive.isEmpty && report.outOfTime == ["Slack"])
        report = record([done, notReached])
        #expect(report.moved.count == 1 && report.failed.count == 1 && report.exitStatus == 1)
        #expect(report.lines.joined().contains("Ran out of time for: Slack"))
    }

    @Test func aHungAppIsNamedOnceForItsMoves() {
        let report = record([.init(app: "Slack", isStranded: true, attempt: .unresponsive, frame: sliver),
                             .init(app: "Slack", isStranded: true, attempt: nil, frame: sliver)])
        #expect(report.unresponsive == ["Slack"] && report.outOfTime.isEmpty)
        #expect(report.failed.count == 2 && report.exitStatus == 1)
    }

    /// The window server has the last word, and a window that is still behind the Dock was not rescued.
    @Test func arrivalIsJudgedByWhereTheWindowIs() {
        #expect(record([.init(app: "A", isStranded: true, attempt: .arrived, frame: Desk.behindDock)]).exitStatus == 1)
        #expect(record([.init(app: "A", isStranded: true, attempt: .notArrived, frame: Desk.lg)]).exitStatus == 0)
        #expect(record([.init(app: "A", isStranded: true, attempt: .arrived, frame: nil)]).exitStatus == 0)
        #expect(record([.init(app: "A", isStranded: true, attempt: .notArrived, frame: nil)]).exitStatus == 1)
    }
}
