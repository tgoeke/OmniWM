import CoreGraphics
import Foundation
import OmniSpaceParkSettings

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
        let managers = mac.applications.windowManagers
        if !options.force, !managers.isEmpty { return .areRunning(managers) }
        guard let target = mac.displays.target else { return .noDisplay }

        var (findings, moves, seen) = look(at: mac, target: target)
        let changes = DisplayChanges(mac)
        if !options.dryRun {
            let mover = Mover(
                mac: mac, changes: changes, displays: mac.displays, target: target, all: options.all,
                deadline: start + limits.moving, settle: limits.settle)
            let landings = mover.run(moves)
            // Read once, because a slow application can still add to it.
            let forbidden = mover.forbidden
            findings.forbidden.formUnion(forbidden)
            findings.unchecked += forbidden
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
        /// The numbers of all listed windows.
        var known: Set<Int>

        mutating func update(_ landings: [Int: Landing]) {
            reported = reported.mapValues { windows in
                windows.map { window in
                    var window = window
                    switch landings[window.id] {
                    case .at(let frame, _): window.frame = frame
                    case .skipped(.other), nil: break
                    // It is in view, hidden or closed now, and its place is not known. So only its number can
                    // tell it from another window, as for a minimized one.
                    case .closed, .skipped: window.kind = .minimized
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
        // A slow application must not lose its windows because of their numbers.
        let numbersEnd = start + limits.reading - limits.request
        let answers = runTogether(applications, until: start + limits.reading) { application -> Result<[AppWindow], NoAnswer> in
            do throws(NoAnswer) {
                var windows = try mac.windows(of: application)
                for index in windows.indices where .now < numbersEnd {
                    windows[index].number = try mac.number(of: windows[index].id)
                }
                return .success(windows)
            } catch { return .failure(error) }
        }
        let reported = answers.compactMapValues { try? $0.get() }
        let answer = listedWindows(on: mac, until: lastAnswer)
        let listed = answer?.windows

        var findings = Findings()
        findings.hasWindowList = answer?.isComplete ?? false
        findings.terminal = mac.terminalName
        findings.forbidden = Set(
            answers.compactMap { if case .failure(let error) = $1, error.isForbidden { $0 } else { nil } })
        findings.unchecked = applications.filter { application in
            guard reported[application] == nil, mac.isRunning(application) else { return false }
            // Many background helpers never answer, and have no window to lose.
            guard application.isBackground, let listed else { return true }
            return listed.contains { $0.pid == application.pid && $0.looksReal }
        }

        let list = WindowList(listed ?? [], reported: reported)
        let known = Set((listed ?? []).map(\.number))
        findings.leftBehind = LeftBehind(list, reported: reported, known: known, displays: mac.displays)
        let seen = Seen(
            reported: reported, lost: (listed ?? []).filter { $0.isLost(on: mac.displays) }, known: known)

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
        let depths = list.depths
        chosen.sort { depths[$0.window.id] ?? .max > depths[$1.window.id] ?? .max }
        var placement = Placement(area: target.usable)
        let moves = chosen.map {
            Move(application: $0.application, window: $0.window, target: placement.place($0.window.frame.size))
        }
        return (findings, moves, seen)
    }

    /// A window can be on its way somewhere during the first look, and a sheet follows the
    /// window that was moved. And any window can get lost during the run, also one that was minimized before.
    private func lookAgain(
        at mac: any MacReader, _ changes: DisplayChanges, _ seen: Seen, _ findings: inout Findings
    ) {
        if options.dryRun, !findings.leftBehind.isEmpty { Thread.sleep(forTimeInterval: limits.settle.inSeconds) }
        let deadline = lastAnswer
        findings.displaysChanged = runTogether([0], until: deadline) { _ in changes.wereSeen() }[0] ?? true
        guard let listed = listedWindows(on: mac, until: deadline) else {
            findings.hasWindowList = false
            return
        }
        if !listed.isComplete { findings.hasWindowList = false }
        var windows = listed.windows
        // Only a complete list shows that a window has closed.
        if !listed.isComplete {
            let now = Set(windows.map(\.number))
            windows += seen.lost.filter { !now.contains($0.number) }
        }
        let list = WindowList(windows, reported: seen.reported)
        findings.leftBehind = LeftBehind(list, reported: seen.reported, known: seen.known, displays: mac.displays)
        // A silent helper had no window before.
        let lost = Set(windows.filter { $0.isLost(on: mac.displays) }.map(\.pid))
        findings.unchecked += mac.applications.filter {
            seen.reported[$0] == nil && lost.contains($0.pid) && !findings.unchecked.contains($0)
        }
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
        case nil:
            // Not a matter of time.
            if !forbidden.contains(move.application) { unconfirmed.append(move.application) }
        }
    }
}
