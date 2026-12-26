import CoreGraphics
import OmniSpaceParkSettings
import TestAppCore

@testable import CheckCore

/// Ways in which a stand-in for `gather-windows` is wrong on purpose.
enum Fault: CaseIterable, Sendable {
    case movesNothing, movesATestWindowInReach, movesTheOwnersWindow, resizes, resizesByAPoint, movesUnderTheMenuBar
    case movesToTheWrongDisplay, leavesItOutOfView, closesTheOwnersWindow, hidesTheOwnersWindow
    case dryRunHidesTheOwnersWindow, dryRunShowsTheOwnersWindow
    case opensTheOwnersWindowAgain, dryRunOpensTheOwnersWindowAgain, dryRunUnminimizes
    case dryRunListsNothing, dryRunCountsWrongly, dryRunListsNoNumber, dryRunListsAnotherNumberWithoutASpace
    case takesTooLong
    case dryRunSaysZeroWithALostWindow, saysZeroWithAFrozenApplication
    case realRunSaysOneWithNothingLost, saysOneAfterARescue
    case printsTheTitleOfTheFrozenApplication
    case printsATitle, printsATitleAsAnApplication, printsATitleForABadOption
    case alwaysSaysZero, saysOneWithNothingLost, acceptsAnything
    case neverEnds, neverEndsWithAFrozenApplication, hidesTheFrozenApplication
    case dryRunMovesTheLostWindow, dryRunMovesAnother
    case unminimizes, movesTheHiddenWindow, doesNotCount, countsWrongly, closesATestWindow
    case mixesUpTheCounts, rescuesAMinimizedWindow, rescuesAHiddenWindow
    case rescuesSkippedWindowsThatAreOutside, countsNothingWhenItRescues, dryRunCountsNothingWithALostWindow
    case dryRunClosesAWindowThatIsNotInView, closesAWindowThatIsNotInView
}

/// A desk with invented windows, and a stand-in for `gather-windows` that works or has one fault.
@MainActor
final class FakeDesk: Desk {
    static let main = Screen(
        frame: CGRect(x: 0, y: 0, width: 3000, height: 2000), usable: CGRect(x: 0, y: 30, width: 3000, height: 1900),
        isMain: true)
    static let right = Screen(
        frame: CGRect(x: 3000, y: -100, width: 1500, height: 2500),
        usable: CGRect(x: 3000, y: -70, width: 1500, height: 2470), isMain: false)

    var fault: Fault?
    var isTrusted = true
    var windowManagers: [WindowManager] = []
    var testApplicationIsRunning = false
    var screens = [main, right]
    var displayFrames: [CGRect] { screens.map(\.frame) }
    var pointer = CGPoint(x: 10, y: 10)
    var list: [Window]? = [
        Window(
            number: 1, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
            frame: CGRect(x: 100, y: 100, width: 800, height: 600)),
        Window(
            number: 2, pid: 2, application: "Mail", isTest: false, isOnScreen: false,
            frame: CGRect(x: 900, y: 100, width: 800, height: 600)),
    ]
    /// The numbers of windows that are closed, minimized or in a hidden application.
    var notOpen: Set<Int> = []
    /// Tabs, helper windows and closed windows, which their application does not report.
    var notReported: Set<Int> = []
    /// Applications that do not say which windows they have.
    var silent: Set<Int32> = []
    /// Called after each test window has opened, so between two runs.
    var afterOpening: (FakeDesk) -> Void = { _ in }
    /// Called before each run of the command.
    var beforeRun: (FakeDesk, _ arguments: [String]) -> Void = { _, _ in }
    /// An application that only the stand-in finds.
    var alsoWouldMove: String?
    /// An application that is busy, so that the stand-in rightly gives status 1.
    var doesNotAnswer: String?
    var cannotOpen: TestWindow?
    /// How each run ends, except for what it does to the windows.
    var changeRun: (inout Run, _ arguments: [String]) -> Void = { _, _ in }
    /// Where macOS puts windows that are wholly outside, instead of leaving them there.
    var macOSPullsBackTo: CGFloat?
    var frozenRecovers = false

    private(set) var kinds: [Int: TestWindow] = [:]
    private(set) var everOpened = 0
    private(set) var runs: [[String]] = []
    private(set) var said: [String] = []
    private(set) var waits: [Duration] = []
    private(set) var limits: Set<Duration> = []
    /// macOS keeps listing them.
    var neverForgetsClosedWindows = false
    /// Closed, but listed until the next wait, as macOS can do.
    private var closing: Set<Int> = []
    private var title = ""

    func windows() -> [Window]? { list }
    func isOpen(_ window: Window) -> Bool { !notOpen.contains(window.number) }

    func reportedWindows(of pid: Int32) -> Set<Int>? {
        silent.contains(pid) ? nil
            : Set((list ?? []).filter { $0.pid == pid }.map(\.number)).subtracting(notReported)
    }

    func open(_ kind: TestWindow, at frame: CGRect, title: String) -> Int? {
        guard kind != cannotOpen else { return nil }
        everOpened += 1
        // The real one takes no title.
        if kind != .frozen { self.title = title }
        let number = 100 + everOpened
        kinds[number] = kind
        var frame = frame
        if let macOSPullsBackTo, frame.minX > 4500 { frame.origin.x = macOSPullsBackTo }
        list?.append(
            Window(
                number: number, pid: Int32(number), application: application(kind), isTest: true,
                isOnScreen: kind != .minimized && kind != .hidden && frame.minX <= 4500, frame: frame))
        afterOpening(self)
        return number
    }

    func isStillFrozen(_ window: Int) -> Bool { !frozenRecovers }

    func close(_ windows: [Int]) {
        closing.formUnion(windows)
        for window in windows { kinds[window] = nil }
    }

    func closeAll() { close(Array(kinds.keys)) }
    func say(_ text: String) { said.append(text) }

    func wait(_ duration: Duration) {
        waits.append(duration)
        guard !neverForgetsClosedWindows else { return }
        list?.removeAll { closing.contains($0.number) }
        closing = []
    }

    private func application(_ kind: TestWindow) -> String {
        (kind == .frozen ? TestAppKind.frozen : .windows).name
    }

    // MARK: The stand-in

    func gatherWindows(_ arguments: [String], limit: Duration) -> Run {
        beforeRun(self, arguments)
        var run = standIn(arguments, limit: limit)
        changeRun(&run, arguments)
        return run
    }

    private func standIn(_ arguments: [String], limit: Duration) -> Run {
        runs.append(arguments)
        limits.insert(limit)
        let hasFrozen = kinds.values.contains(.frozen)
        if fault == .neverEnds || fault == .neverEndsWithAFrozenApplication && hasFrozen && arguments.isEmpty {
            return Run(output: "", status: 137, seconds: limit.inSeconds, ended: false)
        }
        if arguments == ["--no-such-option"] {
            let status: Int32 = fault == .acceptsAnything || fault == .alwaysSaysZero ? 0 : 2
            let extra = fault == .printsATitleForABadOption ? title : ""
            return Run(output: "gather-windows: unknown option \(extra)", status: status, seconds: 0.1)
        }

        let isDryRun = arguments == ["--dry-run"]
        let lost = kinds.keys.filter { number in
            guard let kind = kinds[number], kind == .normal else { return false }
            return list?.first { $0.number == number }.map { $0.frame.minX > 4400 } ?? false
        }.sorted()
        if isDryRun {
            if fault == .dryRunMovesTheLostWindow { lost.forEach { move($0, to: CGPoint(x: 0, y: 30)) } }
            if fault == .dryRunMovesAnother { move(1, by: 5) }
            if fault == .dryRunShowsTheOwnersWindow { change(2) { $0.isOnScreen = true } }
            if fault == .dryRunOpensTheOwnersWindowAgain { openAgain(2) }
            if fault == .dryRunUnminimizes { change(first(.minimized)) { $0.isOnScreen = true } }
            if fault == .dryRunClosesAWindowThatIsNotInView { list?.removeAll { $0.number == 2 } }
            if fault == .dryRunHidesTheOwnersWindow { change(1) { $0.isOnScreen = false } }
        } else {
            rescue(lost)
        }

        var lines: [String] = []
        let isListed = !lost.isEmpty && !(isDryRun && fault == .dryRunListsNothing)
        let count = !isDryRun ? "\(lost.count)" : fault == .dryRunCountsWrongly ? "\(lost.count + 1)"
            : fault == .dryRunListsNoNumber ? title : "\(lost.count)"
        let space = isDryRun && fault == .dryRunListsAnotherNumberWithoutASpace ? "1" : " "
        if isListed { lines += ["\(isDryRun ? "Would move" : "Moved"):", "  Ospark Test Windows:\(space)\(count)"] }
        if let alsoWouldMove { lines.append("  \(alsoWouldMove): 1") }
        if fault == .printsATitle, !title.isEmpty { lines.append("Found \(title)") }
        if fault == .printsATitleAsAnApplication, !title.isEmpty { lines.append("  \(title): 1") }
        if hasFrozen, fault != .hidesTheFrozenApplication { lines.append("Ospark Test Frozen did not answer.") }
        if hasFrozen, fault == .printsTheTitleOfTheFrozenApplication {
            lines.append("Ospark Test Frozen: safe to close")
        }
        if let doesNotAnswer { lines.append("\(doesNotAnswer) did not answer, so its windows could not be checked.") }
        let countsNothing = !lost.isEmpty
            && (isDryRun ? fault == .dryRunCountsNothingWithALostWindow : fault == .countsNothingWhenItRescues)
        if countsNothing {
            lines.append("Skipped: 0 minimized, 0 fullscreen, 0 in hidden applications.")
        } else if fault != .doesNotCount {
            lines.append(counts)
        }

        var status: Int32 = isDryRun && !lost.isEmpty || hasFrozen || doesNotAnswer != nil ? 1 : 0
        if fault == .dryRunSaysZeroWithALostWindow, isDryRun { status = 0 }
        if fault == .saysZeroWithAFrozenApplication, !isDryRun, hasFrozen { status = 0 }
        if fault == .realRunSaysOneWithNothingLost, !isDryRun, lost.isEmpty { status = 1 }
        if fault == .saysOneAfterARescue, !isDryRun, !lost.isEmpty { status = 1 }
        if fault == .alwaysSaysZero { status = 0 }
        if fault == .saysOneWithNothingLost, lost.isEmpty { status = 1 }
        return Run(output: lines.joined(separator: "\n"), status: status, seconds: fault == .takesTooLong ? 10.3 : 1.23)
    }

    private var counts: String {
        func count(_ kind: TestWindow) -> Int { kinds.values.filter { $0 == kind }.count }
        let hidden = fault == .countsWrongly ? 0 : count(.hidden)
        let (minimized, inHidden) = fault == .mixesUpTheCounts
            ? (hidden, count(.minimized)) : (count(.minimized), hidden)
        return "Skipped: \(2 + minimized) minimized, \(count(.fullscreen)) fullscreen, "
            + "\(12 + inHidden) in hidden applications."
    }

    private func rescue(_ lost: [Int]) {
        if fault != .movesNothing {
            for (index, number) in lost.enumerated() {
                move(number, to: CGPoint(x: index * 30, y: (fault == .movesUnderTheMenuBar ? 0 : 30) + index * 30))
                if fault == .movesToTheWrongDisplay { move(number, by: 3100) }
                if fault == .leavesItOutOfView { change(number) { $0.isOnScreen = false } }
                if fault == .resizes { change(number) { $0.frame.size.width /= 2 } }
                if fault == .resizesByAPoint { change(number) { $0.frame.size.height -= 1 } }
            }
        }
        switch fault {
        case .movesATestWindowInReach: move(first(.normal), by: 3)
        case .movesTheOwnersWindow: move(1, by: 3)
        case .closesTheOwnersWindow: list?.removeAll { $0.number == 1 }
        case .closesAWindowThatIsNotInView: list?.removeAll { $0.number == 2 }
        case .opensTheOwnersWindowAgain: openAgain(2)
        case .hidesTheOwnersWindow: change(1) { $0.isOnScreen = false }
        case .unminimizes: change(first(.minimized)) { $0.isOnScreen = true }
        case .movesTheHiddenWindow: move(first(.hidden), by: 3)
        case .rescuesAMinimizedWindow: rescueSkipped(.minimized)
        case .rescuesAHiddenWindow: rescueSkipped(.hidden)
        case .rescuesSkippedWindowsThatAreOutside: rescueSkipped(.minimized, beyond: 4500)
        case .closesATestWindow: list?.removeAll { $0.number == first(.normal) }
        default: break
        }
    }

    /// Only if it is out of reach, and without showing it.
    private func rescueSkipped(_ kind: TestWindow, beyond edge: CGFloat = 4400) {
        for number in kinds.filter({ $0.value == kind }).keys {
            change(number) { if $0.frame.minX > edge { $0.frame.origin = CGPoint(x: 0, y: 30) } }
        }
    }

    private func first(_ kind: TestWindow) -> Int { kinds.filter { $0.value == kind }.keys.min() ?? 0 }

    /// Some applications show a hidden document in a new window at the same place.
    private func openAgain(_ number: Int) {
        change(number) {
            $0.number += 50
            $0.isOnScreen = true
        }
    }

    func change(_ number: Int, _ body: (inout Window) -> Void) {
        guard let index = list?.firstIndex(where: { $0.number == number }) else { return }
        body(&list![index])
    }

    private func move(_ number: Int, to point: CGPoint) {
        change(number) {
            $0.frame.origin = point
            $0.isOnScreen = true
        }
    }

    private func move(_ number: Int, by distance: CGFloat) { change(number) { $0.frame.origin.x += distance } }
}
