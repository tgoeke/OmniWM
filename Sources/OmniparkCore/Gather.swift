import CoreGraphics
import Foundation
import OmniparkSettings

/// The settings of the group `rescue`, which says what each one is for. Times are measured from the
/// start of the run.
public struct Limits: Sendable {
    /// For one request to an application.
    public var request: Duration
    /// A slow application must leave time to move the windows of the others.
    var reading: Duration
    var moving: Duration
    var whole: Duration
    var settle: Duration
    /// At least this long for a window list, even after an application used up the time.
    var lastLook: Duration
    /// Ends a run in which macOS itself does not answer.
    public var watchdog: Duration

    public init(_ settings: Settings) {
        request = settings.time(.rescueRequest)
        reading = settings.time(.rescueReading)
        moving = settings.time(.rescueMoving)
        whole = settings.time(.rescueWhole)
        settle = settings.time(.rescuePauseBeforeLastLook)
        lastLook = settings.time(.rescueLastWindowList)
        watchdog = settings.time(.rescueMacOSDoesNotAnswer)
    }
}

/// One run of `gather-windows`.
public struct Gather: Sendable {
    let options: GatherOptions
    let limits: Limits
    let start: ContinuousClock.Instant

    public init(_ options: GatherOptions, limits: Limits, start: ContinuousClock.Instant) {
        self.options = options
        self.limits = limits
        self.start = start
    }

    public func run(on mac: any Mac) -> Report {
        guard mac.isTrusted else { return .noPermission(terminal: mac.terminalName) }
        if !options.force, mac.applications.contains(where: \.isOmniWM) { return .omniWMIsRunning }
        guard let target = mac.displays.target else { return .noDisplay }

        var (findings, moves, seen) = look(at: mac, target: target)
        let changes = DisplayChanges(mac)
        if !options.dryRun {
            let mover = Mover(
                mac: mac, changes: changes, displays: mac.displays, target: target, all: options.all,
                deadline: start + limits.moving, settle: limits.settle)
            let landings = mover.run(moves)
            for move in moves { findings.add(landings[move.window.id], of: move, on: target) }
            seen.update(landings)
        }
        lookAgain(at: mac, changes, seen, &findings)
        return Report(findings, options: options, targetIsMain: target.isMain)
    }

    /// What the first look saw, to compare with the last one.
    private struct Seen {
        var reported: [Application: [AppWindow]]
        /// The listed windows that were out of reach.
        var lost: [ListedWindow]

        mutating func update(_ landings: [Int: Landing]) {
            reported = reported.mapValues { windows in
                windows.compactMap { window in
                    var window = window
                    switch landings[window.id] {
                    case .at(let frame, _): window.frame = frame
                    case .skipped(.other), nil: break
                    // It is in view, hidden or closed now, so a window that is still lost must be another one.
                    case .closed, .skipped: return nil
                    }
                    return window
                }
            }
        }
    }

    private struct Listed {
        var windows: [ListedWindow]
        /// False if macOS did not say of every window whether it is open.
        var isComplete: Bool
    }

    private func look(at mac: any MacReader, target: Display) -> (Findings, [Move], Seen) {
        let applications = mac.applications
        let answers = runTogether(applications, until: start + limits.reading) { try? mac.windows(of: $0) }
        let reported = answers.compactMapValues { $0 }
        let answer = listedWindows(on: mac, until: lastAnswer)
        let listed = answer?.windows

        var findings = Findings()
        findings.hasWindowList = answer?.isComplete ?? false
        findings.unchecked = applications.filter { application in
            guard reported[application] == nil, mac.isRunning(application) else { return false }
            // Many background helpers never answer, and have no window to lose.
            guard application.isBackground, let listed else { return true }
            return listed.contains { $0.pid == application.pid && $0.looksReal }
        }

        let list = WindowList(listed ?? [], reported: reported)
        findings.leftBehind = LeftBehind(list, reported: reported, displays: mac.displays)
        let seen = Seen(reported: reported, lost: (listed ?? []).filter { $0.isLost(on: mac.displays) })

        var chosen: [(application: Application, window: AppWindow)] = []
        for application in applications {
            for window in reported[application] ?? [] {
                let choice = Choice(
                    window, inHiddenApplication: application.isHidden, displays: mac.displays, target: target,
                    all: options.all)
                if case .move(let isLost) = choice {
                    if isLost { findings.lost += 1 }
                    chosen.append((application, window))
                } else {
                    findings.count(choice)
                }
            }
        }
        findings.toMove = chosen.map(\.application)

        // Back to front, so that each window leaves the title bar of the one behind it in view.
        chosen.sort { list.depths[$0.window.id] ?? .max > list.depths[$1.window.id] ?? .max }
        var placement = Placement(area: target.usable)
        let moves = chosen.map {
            Move(application: $0.application, window: $0.window, target: placement.place($0.window.frame.size))
        }
        return (findings, moves, seen)
    }

    /// A window can be on its way somewhere during the first look, and a sheet follows the
    /// window that was moved. Also needed if every lost window seemed to be reported: one that recovered by
    /// itself can have been taken for another one at the same place.
    private func lookAgain(
        at mac: any MacReader, _ changes: DisplayChanges, _ seen: Seen, _ findings: inout Findings
    ) {
        if options.dryRun, !findings.leftBehind.isEmpty { Thread.sleep(forTimeInterval: limits.settle.inSeconds) }
        let deadline = lastAnswer
        findings.displaysChanged = runTogether([0], until: deadline) { _ in changes.wereSeen() }[0] ?? true
        guard !seen.lost.isEmpty else { return }
        guard let listed = listedWindows(on: mac, until: deadline) else {
            findings.hasWindowList = false
            return
        }
        if !listed.isComplete { findings.hasWindowList = false }
        let now = Dictionary(listed.windows.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        // Only a complete list shows that a window has closed.
        let lost = seen.lost.compactMap { now[$0.number] ?? (listed.isComplete ? nil : $0) }
        let list = WindowList(lost, reported: seen.reported)
        findings.leftBehind = LeftBehind(list, reported: seen.reported, displays: mac.displays)
    }

    private var lastAnswer: Instant { max(min(start + limits.whole, .now + limits.request), .now + limits.lastLook) }

    /// Those on the screen, front to back, and then the open ones that macOS does not list there, because
    /// they are wholly outside every display. Nil if macOS gives no list of those on the screen.
    private func listedWindows(on mac: any MacReader, until deadline: Instant) -> Listed? {
        // Each has its own answer, so that one without an answer does not take the others with it.
        let onScreen = runTogether([0], until: deadline) { _ in mac.listedWindows() }[0] ?? nil
        guard var windows = onScreen else { return nil }
        let offScreen = { runTogether([0], until: deadline) { _ in mac.offScreenWindows() }[0] ?? nil }
        let first = offScreen()
        let refused = refusedNumbers(first ?? [], on: mac)
        // A window that has just closed is gone now. For any other one, it is not known if it is lost.
        let again = refused.isEmpty ? [] : offScreen()
        let isAnswered = again.map { refused.isDisjoint(with: refusedNumbers($0, on: mac)) } ?? false
        var numbers = Set(windows.map(\.number))
        for other in (first ?? []) + (again ?? [])
        where other.isOpenHere == true && numbers.insert(other.window.number).inserted {
            windows.append(other.window)
        }
        return Listed(windows: windows, isComplete: first != nil && isAnswered)
    }

    /// The windows that would be out of reach if they are open, but macOS refused to say whether they are.
    private func refusedNumbers(_ windows: [OffScreenWindow], on mac: any MacReader) -> Set<Int> {
        let pids = Set(mac.applications.filter { !$0.isHidden }.map(\.pid))
        return Set(
            windows.filter { $0.isOpenHere == nil && pids.contains($0.window.pid) && $0.window.isLost(on: mac.displays) }
                .map(\.window.number))
    }
}

extension Findings {
    mutating func count(_ choice: Choice) {
        switch choice {
        case .inHiddenApplication: inHiddenApplications += 1
        case .minimized: minimized += 1
        case .fullscreen: fullscreen += 1
        case .other, .leave, .move: break
        }
    }

    fileprivate mutating func add(_ landing: Landing?, of move: Move, on target: Display) {
        switch landing {
        case .closed: break
        case .skipped(.other): stuck.append(move.application)
        case .skipped(let choice): count(choice)
        case .at(let frame, let asked) where target.reaches(frame) && frame.fits(asked, in: target.usable):
            moved.append(move.application)
        case .at(let frame, _) where target.reaches(frame) && !frame.isClose(to: move.window.frame):
            misfit.append(move.application)
        case .at: stuck.append(move.application)
        case nil: unconfirmed.append(move.application)
        }
    }
}
