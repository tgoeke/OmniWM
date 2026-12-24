import AppKit
import CVirtualDisplay
import OmniparkCore

let usage = """
    Usage: parktest <command>

      plan                       Show your displays and where the parking display would go. Changes nothing.
      own                        Create the display and park parktest's own windows on it, then clean up.
      apps --apps "Notes,Slack"  The same, with one open window of each application you name (name or bundle ID).
      restore                    Put application windows back after parktest was killed.

    Options for own and apps:
      --hold <minutes>   Keep the windows parked longer (up to 240), for sleep and kill tests.
      --put-back         If macOS shifts your physical displays when the new one appears, put them back.
                         Without this option, parktest stops and removes its display instead.

    Ctrl-C returns the windows and removes the display.
    Exit status: 0 everything went well, 1 a problem was found or the test ended early, 2 it could not run.
    """

func refuse(_ message: String) -> Never {
    fputs("parktest: \(message)\n", stderr)
    exit(2)
}

let folders = Folders()

func locateRescue() -> String? {
    RescueCommand.locate(executable: Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]),
                         path: ProcessInfo.processInfo.environment["PATH"] ?? "", home: FileManager.default.homeDirectoryForCurrentUser,
                         isExecutable: FileManager.default.isExecutableFile(atPath:))
}

@MainActor
func plan() -> Never {
    let live = LiveDisplays.current()
    print("Physical displays:")
    for state in live.states { print("  \(state.summary)") }
    guard let origin = ParkingSpot.origin(physical: live.bounds) else { refuse("No physical display is active.") }
    let spot = CGRect(origin: origin, size: CGSize(width: ParkingIdentity.width, height: ParkingIdentity.height))
    let corner = live.states.first { $0.bounds.maxX == origin.x && $0.bounds.maxY == origin.y }?.name ?? "a display"
    print("The parking display would go at \(Geometry.describe(spot)), touching only the bottom-right corner of \(corner).")
    print("Touches a display along an edge: \(ParkingSpot.isIsolated(spot, from: live.bounds) ? "no" : "YES, do not run the test")")
    print("")
    print("Private macOS interface: \(OPVirtualDisplay.missingInterface().map { "MISSING OR CHANGED: \($0)" } ?? "present")")
    print("Parking display right now: \(live.parkingID == nil ? "none" : "PRESENT")")
    print("OmniWM: \(Processes.isOmniWMRunning ? "RUNNING, quit it before a test" : "not running")")
    print("gather-windows: \(locateRescue() ?? "NOT FOUND, build or install it first")")
    print("Accessibility permission for \(Processes.hostName()): \(AX.isTrusted ? "granted" : "MISSING, needed for apps, restore and gather-windows")")
    if folders.frames.exists { print("A killed test left windows to put back. Run: parktest restore") }
    print("\nNothing was changed.")
    // Last, because the README tells the owner to look here after a kill test.
    if let before = try? folders.displays.read() {
        let changes = DisplayChange.between(before, live.states)
        print("Physical displays compared with just before the last test: "
            + (changes.isEmpty ? "the same" : changes.map(\.summary).joined(separator: "; ")))
    }
    exit(0)
}

@MainActor
func test(_ options: ParkCommand.Options, apps names: [String]?) -> Never {
    if Processes.isOmniWMRunning { refuse("OmniWM is running. Quit it first.") }
    guard let rescue = locateRescue() else { refuse("gather-windows was not found next to parktest or installed. Build it first.") }
    if let missing = OPVirtualDisplay.missingInterface() { refuse("This macOS does not have the expected private interface: \(missing)") }
    let live = LiveDisplays.current()
    if live.physical.isEmpty { refuse("No physical display is active.") }
    if live.parkingID != nil { refuse("A parking display already exists. Quit the program that made it first.") }
    if folders.frames.exists { refuse("A killed test left windows to put back. Run \"parktest restore\" first.") }
    if !AX.isTrusted {
        let help = Processes.permissionHelp(host: Processes.hostName())
        if names != nil { refuse(help) }
        print("Note: gather-windows would not work yet. \(help)\n")
    }
    var chosen: [RunningApp] = []
    if let names {
        do { chosen = try RunningApp.resolve(names, among: runningApps()) } catch { refuse("\(error)") }
        let ancestors = Processes.ancestors()
        if let host = chosen.first(where: { ancestors.contains($0.pid) }) {
            refuse("\(host.name) is running this test. Its window has to stay visible, so choose another application.")
        }
    }
    guard TestLock.acquire(folders) else { refuse("Another parktest is running, or \(folders.state.path) is not writable.") }
    do { try folders.displays.write(live.states) } catch { refuse("Cannot write to \(folders.state.path): \(error.localizedDescription)") }

    AX.setTimeout()
    Signals.install()
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.finishLaunching()
    let reporter = Reporter(folder: folders.logs)
    if reporter.url == nil { refuse("Cannot write a results log in \(folders.logs.path).") }
    reporter.note("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    reporter.say("If you ever cannot reach a window, run: \(rescue)")
    reporter.say("Physical displays before the test:")
    let session = Session(options: options, folders: folders, reporter: reporter, before: live.states)
    exit(session.run {
        if names == nil { return try ownWindows(on: live) }
        return try appWindows(chosen, live: live)
    })
}

@MainActor
func ownWindows(on live: LiveDisplays) throws -> [OwnWindow] {
    // The first is larger than the parking display.
    let windows = live.physical.enumerated().map { OwnWindow(index: $0, display: $1, isLarge: $0 == 0) }
    let end = Date(timeIntervalSinceNow: 1)
    while Date() < end {
        if let event = NSApp.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
    guard windows.allSatisfy({ $0.recordOriginal() }) else { throw Stopped(reason: "parktest could not open its own windows.") }
    return windows
}

@MainActor
func appWindows(_ apps: [RunningApp], live: LiveDisplays) throws -> [AppWindow] {
    let server = Dictionary((WindowServer.windows() ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var subjects: [AppWindow] = [], saved: [SavedFrames.Window] = []
    for app in apps {
        let windows: [AXWindow]
        do { windows = try AX.windows(pid: app.pid) } catch { throw Stopped(reason: "\(app.name): \(explain(error)). Nothing was moved.") }
        let usable = windows.lazy.compactMap { window -> (AXWindow, ServerWindow)? in
            guard window.kind == .ordinary, !window.isMinimized, !window.isFullscreen, let id = window.windowID, let entry = server[id],
                  entry.isOnScreen, Reachability.isReachable(entry.bounds, usable: live.usable, parking: nil) else { return nil }
            return (window, entry)
        }.first
        guard let (window, entry) = usable else {
            throw Stopped(reason: "\(app.name) has no ordinary visible window on this Space. Nothing was moved.")
        }
        subjects.append(AppWindow(label: app.name, id: entry.id, original: entry.bounds, window: window))
        saved.append(.init(windowID: entry.id, pid: app.pid, bundleID: app.bundleID, app: app.name, frame: entry.bounds))
    }
    do {
        try folders.frames.write(SavedFrames(bootSession: Processes.bootSession, savedAt: Date(), windows: saved))
    } catch { throw Stopped(reason: "The original positions could not be saved, so nothing was moved.") }
    return subjects
}

func runningApps() -> [RunningApp] {
    NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map {
        RunningApp(name: $0.localizedName ?? "", bundleID: $0.bundleIdentifier ?? "", pid: $0.processIdentifier)
    }
}

@MainActor
func restore() -> Never {
    guard folders.frames.exists else { print("There is nothing to restore."); exit(0) }
    if Processes.isOmniWMRunning { refuse("OmniWM is running. Quit it first.") }
    guard AX.isTrusted else { refuse(Processes.permissionHelp(host: Processes.hostName())) }
    guard TestLock.acquire(folders) else { refuse("parktest is still running. Press Ctrl-C in its terminal instead.") }
    let saved: SavedFrames
    do {
        guard let contents = try folders.frames.read() else { print("There is nothing to restore."); exit(0) }
        saved = contents
    } catch { refuse("\(folders.frames.url.path) cannot be read. Run gather-windows, then delete that file.") }
    guard saved.bootSession == Processes.bootSession else {
        try? folders.frames.remove()
        print("The Mac restarted since that test, so its windows no longer exist. If a window is out of reach, run gather-windows.")
        exit(0)
    }
    AX.setTimeout()
    let reporter = Reporter(folder: folders.logs)
    let live = LiveDisplays.current()
    guard let windows = WindowServer.windows() else { refuse("macOS did not provide the list of windows. The saved positions are kept. Try again.") }
    reporter.say("RESTORE. Question 3, where windows went when the tool was killed:")
    reporter.say("  Parking display: \(live.parkingID == nil ? "gone" : "still present")")
    var isComplete = true
    for entry in saved.windows {
        guard let now = windows.first(where: { $0.id == entry.windowID && $0.pid == entry.pid }) else {
            reporter.say("  \(entry.app): the window was closed")
            continue
        }
        let place = live.physical.max {
            let a = Geometry.overlap(now.bounds, $0.state.bounds), b = Geometry.overlap(now.bounds, $1.state.bounds)
            return a.width * a.height < b.width * b.height
        }
        let isReachable = Reachability.isReachable(now.bounds, usable: live.usable, parking: live.parking)
        reporter.say("  \(entry.app): found at \(Geometry.describe(now.bounds)), "
            + (isReachable ? "on \(place?.state.name ?? "a display")" : "OUT OF REACH"))
        let isInPlace = Geometry.isClose(now.bounds, entry.frame)
        do {
            guard Reachability.isReachable(entry.frame, usable: live.usable, parking: live.parking) else {
                throw Stopped(reason: "its original place is not on a display any more")
            }
            // Asked even if the window is in place: a hung application may still carry out the move to the parking display.
            let window = try AX.windows(pid: entry.pid).first { $0.windowID == entry.windowID }
            if isInPlace, window == nil { reporter.say("    already in its original place"); continue }
            guard let window else {
                throw Stopped(reason: "Accessibility cannot see it. It may be on another Space")
            }
            let subject = AppWindow(label: entry.app, id: entry.windowID, original: entry.frame, window: window)
            guard try subject.putBack() else { throw Stopped(reason: "it did not return exactly") }
            reporter.say(isInPlace ? "    already in its original place" : "    returned to \(Geometry.describe(entry.frame))")
        } catch {
            isComplete = false
            reporter.say("    NOT RETURNED: \((error as? Stopped)?.reason ?? explain(error))")
        }
    }
    if isComplete { try? folders.frames.remove() } else {
        reporter.say("If you cannot reach a window, run gather-windows. To give up on the saved places, delete \(folders.frames.url.path)")
    }
    if let url = reporter.url { print("Results log: \(url.path)") }
    exit(isComplete ? 0 : 1)
}

let command: ParkCommand
do { command = try ParkCommand(parsing: Array(CommandLine.arguments.dropFirst())) } catch { refuse("\(error)\n\n\(usage)") }
switch command {
case .help: print(usage)
case .plan: plan()
case .restore: restore()
case let .own(options): test(options, apps: nil)
case let .apps(names, options): test(options, apps: names)
}
