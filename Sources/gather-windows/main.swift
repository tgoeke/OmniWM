import AppKit
import OmniparkCore

let usage = """
    Usage: gather-windows [--all] [--dry-run] [--force]

    Moves windows that you cannot reach back to the main display. It works without OmniWM.

      --all       Gather every ordinary window, not only those out of reach
      --dry-run   Say what would move, and change nothing
      --force     Run even though OmniWM is running

    Minimized windows, hidden applications and fullscreen windows are left alone.
    It needs the Accessibility permission for the terminal you run it from.

    Exit status: 0 nothing is left out of reach, 1 some windows are, 2 it could not run.
    """

func stop(_ message: String) -> Never {
    fputs("gather-windows: \(message)\n", stderr)
    exit(2)
}

struct App: Sendable {
    let pid: pid_t, name: String, isHidden: Bool
}

struct Move: Sendable {
    let window: AXWindow, app: String, area: CGRect, target: CGRect, resize: Bool, isStranded: Bool
}

let options: GatherOptions
do { options = try GatherOptions(parsing: Array(CommandLine.arguments.dropFirst())) } catch { stop("\(error)\n\n\(usage)") }
if options.help { print(usage); exit(0) }

if Processes.isOmniWMRunning, !options.force {
    stop("OmniWM is running. It hides windows on purpose and would hide them again. Quit OmniWM first, or use --force.")
}
guard AX.isTrusted else { stop(Processes.permissionHelp(host: Processes.hostName())) }
AX.setTimeout()

let displays = LiveDisplays.current()
let usable = displays.usable, parking = displays.parking
guard let area = displays.destination else { stop("No physical display is active.") }
guard let server = WindowServer.windows() else { stop("macOS did not provide the list of windows.") }

let owners = Set(server.map(\.pid))
let apps = NSWorkspace.shared.runningApplications.filter { owners.contains($0.processIdentifier) && $0.activationPolicy != .prohibited }
    .map { App(pid: $0.processIdentifier, name: $0.localizedName ?? "Process \($0.processIdentifier)", isHidden: $0.isHidden) }
    .sorted { ($0.name, $0.pid) < ($1.name, $1.pid) }
let regular = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(\.processIdentifier))

var report = GatherReport()
report.isDryRun = options.dryRun
let serverFrames = Dictionary(server.map { ($0.id, $0.bounds) }, uniquingKeysWith: { a, _ in a })
var listed: [WindowFacts] = [], moves: [[Move]] = [], unresponsive: Set<pid_t> = [], refused: Set<pid_t> = []

let answers = Parallel.run(apps, seconds: 4) { app in Result { () throws(AXFailure) in try AX.windows(pid: app.pid) } }
for (app, answer) in zip(apps, answers) {
    guard case let .success(windows)? = answer else {
        // An application that refuses at once has no Accessibility support. Its stranded windows are reported below.
        if case .failure(.refused)? = answer { refused.insert(app.pid); continue }
        unresponsive.insert(app.pid)
        report.unresponsive.append(app.name)
        continue
    }
    var own: [Move] = []
    for window in windows {
        let facts = WindowFacts(windowID: window.windowID, pid: app.pid, app: app.name,
                                frame: window.windowID.flatMap { serverFrames[$0] } ?? window.frame, kind: window.kind,
                                isMinimized: window.isMinimized, isFullscreen: window.isFullscreen, isAppHidden: app.isHidden,
                                isOrdinaryLevel: window.windowID.map { serverFrames[$0] != nil } ?? true)
        listed.append(facts)
        switch GatherRules.action(for: facts, usable: usable, parking: parking, all: options.all) {
        case .leave: break
        case let .skip(reason): report.skipped[reason, default: 0] += 1
        case .move:
            let index = moves.reduce(own.count) { $0 + $1.count }
            let target = GatherRules.placement(size: facts.frame.size, index: index, area: area)
            own.append(Move(window: window, app: app.name, area: area, target: target, resize: target.size != facts.frame.size,
                            isStranded: !Reachability.isReachable(facts.frame, usable: usable, parking: parking)))
        }
    }
    if !own.isEmpty { moves.append(own) }
}

let hidden = Set(apps.filter(\.isHidden).map(\.pid))
report.record(unlisted: GatherRules.unlisted(server: server, listed: listed, regular: regular, unanswered: unresponsive.union(refused),
                                             ignoringPIDs: hidden, usable: usable, parking: parking), unresponsive: unresponsive)
report.strandedCount = moves.joined().filter(\.isStranded).count

if options.dryRun {
    report.moved = moves.joined().map(\.app)
} else {
    let results = Parallel.run(groups: moves, seconds: 4) { move -> GatherReport.Attempt in
        do {
            let arrived = try move.window.place(move.target, resize: move.resize) {
                Reachability.isReachable($0, usable: [move.area], parking: nil)
            }
            return arrived ? .arrived : .notArrived
        } catch {
            return error as? AXFailure == .unresponsive ? .unresponsive : .notArrived
        }
    } stop: { $0 == .unresponsive }
    let after = Dictionary((WindowServer.windows() ?? []).map { ($0.id, $0.bounds) }, uniquingKeysWith: { a, _ in a })
    for (group, attempts) in zip(moves, results) {
        report.record(zip(group, attempts).map { move, attempt in
            .init(app: move.app, isStranded: move.isStranded, attempt: attempt, frame: move.window.windowID.flatMap { after[$0] })
        }, area: area, usable: usable, parking: parking)
    }
}

for line in report.lines { print(line) }
exit(report.exitStatus)
