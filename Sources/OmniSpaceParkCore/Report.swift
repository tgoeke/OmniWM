import OmniSpaceParkSettings

/// What a run found and did. An application is listed once for each of its windows.
struct Findings: Sendable {
    var lost = 0
    var toMove: [Application] = []
    var moved: [Application] = []
    /// Moved, but not wholly in view, or with the wrong size.
    var misfit: [Application] = []
    var stuck: [Application] = []
    /// Not known where they are, because there was no answer in time.
    var unconfirmed: [Application] = []
    var unchecked: [Application] = []
    /// Those that the terminal may not control. Each one that matters is in `unchecked` too.
    var forbidden: Set<Application> = []
    var terminal: String?
    var leftBehind = LeftBehind()
    var minimized = 0
    var fullscreen = 0
    var inHiddenApplications = 0
    var hasWindowList = true
    var displaysChanged = false
}

public struct Report: Equatable, Sendable {
    public let lines: [String]
    public let status: Int32

    public var text: String { lines.joined(separator: "\n") }

    static func noPermission(terminal: String?) -> Report {
        Report(cannotRun: [
            "\(terminalOrUnknown(terminal)) needs permission to control other applications.",
            "Allow it in System Settings > Privacy & Security > System & App Protection Override, then run the command "
                + "again. Before macOS 27.3, the list is called Device Control and Data Access.",
        ])
    }

    static func areRunning(_ managers: [WindowManager]) -> Report {
        Report(cannotRun: managers.flatMap {
            ["\($0.rawValue) is running, and it would move the windows again.", "Quit \($0.rawValue) first, or use --force."]
        })
    }

    static let noDisplay = Report(cannotRun: ["No visible display was found."])

    private init(cannotRun reason: [String]) {
        lines = reason + ["Nothing was moved."]
        status = 2
    }

    init(_ findings: Findings, options: GatherOptions, targetIsMain: Bool) {
        let display = targetIsMain ? "the main display" : "the largest visible display"
        let moving = options.dryRun ? findings.toMove : findings.moved
        var lines: [String] = []

        if findings.displaysChanged {
            lines.append(
                "The displays changed during this run, or macOS did not answer. Run this again, because what "
                    + "follows may be out of date.")
        }
        if !moving.isEmpty {
            let verb = options.dryRun ? "Would move" : "Moved"
            lines.append("\(verb) \(windows(moving.count)) to \(display):")
            lines += perApplication(moving)
        }
        if !findings.misfit.isEmpty {
            lines.append(
                "Moved \(windows(findings.misfit.count)) to \(display), but not wholly into view, or with the wrong "
                    + "size:")
            lines += perApplication(findings.misfit)
        }
        if !findings.stuck.isEmpty {
            lines.append("Could not move \(windows(findings.stuck.count)):")
            lines += perApplication(findings.stuck)
        }
        if !findings.unconfirmed.isEmpty {
            lines.append(
                "Could not finish with \(windows(findings.unconfirmed.count)) in time. "
                    + "\(findings.unconfirmed.count == 1 ? "It" : "They") may have moved, or may still move:")
            lines += perApplication(findings.unconfirmed)
        }
        for name in Set(findings.unchecked.filter { !findings.forbidden.contains($0) }.map(\.name)).sorted() {
            lines.append("\(name) did not answer, so its windows could not be checked.")
        }
        for name in Set(findings.unchecked.filter(findings.forbidden.contains).map(\.name)).sorted() {
            lines.append(
                "\(terminalOrUnknown(findings.terminal)) may not control \(name), so its windows could not be checked.")
        }
        for (name, count) in counts(findings.leftBehind.unreported) {
            lines.append(
                "\(name) does not report \(windows(count)) out of reach, so this command cannot move "
                    + "\(count == 1 ? "it" : "them"). Quit \(name) and open it again.")
        }
        for (name, count) in counts(findings.leftBehind.maybeSheets) {
            lines.append(
                "\(name) has \(count) more \(count == 1 ? "window" : "windows") out of reach. "
                    + (count == 1
                        ? "It may be a sheet, which follows its window. If it does"
                        : "They may be sheets, which follow their windows. If they do")
                    + " not come back with the others, quit \(name) and open it again.")
        }
        for (name, count) in counts(findings.leftBehind.dialogs) {
            lines.append(
                "\(name) has \(count) \(count == 1 ? "dialog or panel" : "dialogs or panels") out of reach. "
                    + "This command does not move dialogs or panels.")
        }
        for (name, count) in counts(findings.leftBehind.lostMeanwhile) {
            lines.append("\(name) has \(windows(count)) that went out of reach during this run. Run this again.")
        }
        if !findings.hasWindowList {
            lines.append(
                "macOS gave no complete window list, so some windows that applications do not report could not be checked.")
        }

        let failed = findings.displaysChanged || !findings.misfit.isEmpty || !findings.unconfirmed.isEmpty
            || !findings.stuck.isEmpty || !findings.unchecked.isEmpty || !findings.leftBehind.isEmpty
            || !findings.hasWindowList
        if lines.isEmpty {
            lines.append(options.all ? "Every window is already on \(display)." : "No window is out of reach.")
        }
        lines.append(
            "Skipped: \(findings.minimized) minimized, \(findings.fullscreen) fullscreen, "
                + "\(findings.inHiddenApplications) in hidden applications.")
        lines.append(
            "Only the Spaces in view were checked. For a window on another Space, switch to it and run this again.")

        self.lines = lines
        status = failed || options.dryRun && findings.lost > 0 ? 1 : 0
    }
}

private func terminalOrUnknown(_ name: String?) -> String { name ?? "The application that runs this command" }

private func windows(_ count: Int) -> String { count == 1 ? "1 window" : "\(count) windows" }

private func counts(_ applications: [Application]) -> [(name: String, count: Int)] {
    Dictionary(grouping: applications, by: \.name).map { ($0.key, $0.value.count) }.sorted { $0.name < $1.name }
}

private func perApplication(_ applications: [Application]) -> [String] {
    counts(applications).map { "  \($0.name): \($0.count)" }
}
