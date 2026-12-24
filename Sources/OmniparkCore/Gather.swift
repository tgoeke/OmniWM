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
        if !options.dryRun {
            let mover = Mover(mac: mac, target: target, deadline: start + limits.moving, settle: limits.settle)
            let landings = mover.run(moves)
            for move in moves {
                switch landings[move.window.id] {
                case .closed: break
                case .at(let frame) where target.reaches(frame)
                    && (frame.isClose(to: move.target) || !frame.isClose(to: move.window.frame)):
                    findings.moved.append(move.application)
                default: findings.stuck.append(move.application)
                }
            }
            seen.update(landings)
        }
        lookAgain(at: mac, seen, &findings)
        return Report(findings, options: options, targetIsMain: target.isMain)
    }

    /// What the first look saw, to compare with the last one.
    private struct Seen {
        var reported: [Application: [AppWindow]]
        /// The numbers of the listed windows that were out of reach.
        var lost: Set<Int>

        mutating func update(_ landings: [Int: Landing]) {
            reported = reported.mapValues { windows in
                windows.compactMap { window in
                    var window = window
                    switch landings[window.id] {
                    case .closed: return nil
                    case .at(let frame): window.frame = frame
                    case nil: break
                    }
                    return window
                }
            }
        }
    }

    private func look(at mac: any MacReader, target: Display) -> (Findings, [Move], Seen) {
        let applications = mac.applications
        let answers = runTogether(applications, until: start + limits.reading) { try? mac.windows(of: $0) }
        let reported = answers.compactMapValues { $0 }
        let listed = listedWindows(on: mac)

        var findings = Findings()
        findings.hasWindowList = listed != nil
        findings.unchecked = applications.filter { application in
            guard reported[application] == nil, mac.isRunning(application) else { return false }
            // Many background helpers never answer, and have no window to lose.
            guard application.isBackground, let listed else { return true }
            return listed.contains { $0.pid == application.pid && $0.looksReal }
        }

        let list = WindowList(listed ?? [], reported: reported)
        findings.leftBehind = LeftBehind(list, reported: reported, displays: mac.displays)
        let seen = Seen(
            reported: reported, lost: Set((listed ?? []).filter { $0.isLost(on: mac.displays) }.map(\.number)))

        var chosen: [(application: Application, window: AppWindow)] = []
        for application in applications {
            for window in reported[application] ?? [] where window.kind != .other {
                if application.isHidden {
                    findings.inHiddenApplications += 1
                } else if window.kind == .minimized {
                    findings.minimized += 1
                } else if window.kind == .fullscreen {
                    findings.fullscreen += 1
                } else {
                    let isLost = !mac.displays.reach(window.frame)
                    if isLost { findings.lost += 1 }
                    if isLost || options.all && !window.frame.isInside(target.usable) {
                        chosen.append((application, window))
                    }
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
    /// window that was moved.
    private func lookAgain(at mac: any MacReader, _ seen: Seen, _ findings: inout Findings) {
        guard !findings.leftBehind.isEmpty else { return }
        if options.dryRun { Thread.sleep(forTimeInterval: limits.settle.inSeconds) }
        guard let listed = listedWindows(on: mac) else { return }
        let list = WindowList(listed.filter { seen.lost.contains($0.number) }, reported: seen.reported)
        findings.leftBehind = LeftBehind(list, reported: seen.reported, displays: mac.displays)
    }

    private func listedWindows(on mac: any MacReader) -> [ListedWindow]? {
        let deadline = max(min(start + limits.whole, .now + limits.request), .now + limits.lastLook)
        return runTogether([0], until: deadline) { _ in mac.listedWindows() }[0] ?? nil
    }
}
