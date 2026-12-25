import CoreGraphics
import Foundation
import OmniparkSettings

/// `parktest restore`: returns the windows that a killed `parktest apps` left hidden. It creates no
/// display and moves none.
@MainActor
public struct ParkingRestore {
    private struct Window {
        let saved: SavedWindows.Window
        let home: SavedWindows.Display?
        let found: String?
        var state: WindowState
        /// Nil until displays are there to choose it from. The window is not moved before that.
        var target: CGRect?
        var wasAsked = false
        var isBack = false
    }

    private let mac: any ParkingMac
    private let file: SettingsFile
    private let limits: ParkingLimits

    /// With a bad settings file, it says what is wrong and uses the defaults.
    public init(on mac: any ParkingMac, settings file: SettingsFile) {
        self.mac = mac
        self.file = file
        limits = ParkingLimits(file.settings)
    }

    private var gatherWindows: String { mac.gatherWindows ?? "gather-windows" }

    public func run() -> ParkingReport {
        if let problem = file.problem { mac.say(problem + "\nThe defaults are used.") }
        if let problem = mac.lockProblem() { return stopped([problem]) }
        let saved: SavedWindows
        switch SavedFile(on: mac) {
        case .none: return ParkingReport(lines: ["No positions are saved, so there is nothing to restore."], status: 0)
        case .damaged: return setAside("The saved positions are damaged or cannot be read.")
        case .windows(let windows): saved = windows
        }
        guard saved.needsRestoring else {
            let lines = ["The last test hid only test windows, which closed with it. There is nothing to restore."]
            return mac.deleteSaved()
                ? ParkingReport(lines: lines, status: 0)
                : ParkingReport(lines: lines + [.savedNotDeleted(mac.savedPath)], status: 1)
        }
        guard let macStart = mac.macStart else {
            return kept(["macOS did not say when it started, so the saved windows cannot be told apart from others."])
        }
        guard macStart == saved.macStart else {
            return setAside("The Mac has restarted since the positions were saved, so they fit no open window.")
        }

        var problems = mac.accessProblems
        if mac.applications.contains(where: \.isOmniWM) { problems.append(.omniWMIsRunning) }
        guard problems.isEmpty else { return kept(problems) }
        // Without a list, every window would seem to be closed.
        guard mac.listedWindows() != nil else { return kept(["macOS gave no window list."]) }
        return restore(saved).adding(file.settings.changes(for: .parktest))
    }

    // MARK: Nothing is moved

    private func stopped(_ lines: [String]) -> ParkingReport {
        ParkingReport(lines: lines + ["No window was moved."], status: 2)
    }

    private func kept(_ lines: [String]) -> ParkingReport { stopped(lines + ["The saved positions were kept."]) }

    private func setAside(_ reason: String) -> ParkingReport {
        let path = mac.setSavedAside()
        return stopped([
            reason,
            path.map { "The file was set aside, so the next test can start: \($0)" }
                ?? "The file could not be set aside. Delete it before the next test: \(mac.savedPath)",
            "If a window is out of reach, run \(gatherWindows)",
        ])
    }

    // MARK: Returning

    private func restore(_ saved: SavedWindows) -> ParkingReport {
        mac.say("Waiting until the displays are steady.")
        var end = mac.awake + limits.waking
        guard var displays = steadyDisplays(like: saved, until: &end) else {
            return kept(["The displays did not become steady within \(limits.waking.plainText), or macOS listed none."])
        }
        var mark = mac.sleepMark
        var windows = saved.windows.map { window in
            let state = mac.state(of: window)
            return Window(
                saved: window, home: saved.home(of: window),
                found: state.frame.map { "\($0.text), \(displays.nameShowingMost(of: $0))" }, state: state)
        }
        while true {
            move(&windows, of: saved, on: displays, since: mark)
            let isUnchanged = readings(like: saved).allSatisfy { reading in
                reading.displays?.map { $0.completed(from: displays) }.arrangement == displays.arrangement
            }
            if isUnchanged, !mac.hasSlept(since: mark) { break }
            // The places were chosen for other displays. After sleep, these get the whole time again.
            if mac.hasSlept(since: mark) { end = mac.awake + limits.waking }
            guard let now = steadyDisplays(like: saved, until: &end) else {
                return ParkingReport(
                    lines: [
                        "The displays kept changing, so the windows may not be in their place.",
                        "The saved positions were kept. Run parktest restore again.",
                    ], status: 1)
            }
            (displays, mark) = (now, mac.sleepMark)
        }

        let visible = mac.usableDisplays(displays.physical)
        for index in windows.indices where windows[index].state.frame != nil {
            // Only a window that its application reports can be back. Any other one may be closed but kept.
            windows[index].state = mac.state(of: windows[index].saved)
            guard case .open(let frame) = windows[index].state else { continue }
            windows[index].isBack =
                windows[index].target.map(frame.isWithinOnePoint) == true && visible.reach(frame)
        }
        return report(windows, saved, displays)
    }

    /// After waking or a crash, displays can vanish, move and return for some seconds. The wait is
    /// longer if they are not as they were saved. Nil if they are not steady in time. The time starts again
    /// when the Mac wakes.
    private func steadyDisplays(like saved: SavedWindows, until end: inout Duration) -> [ConnectedDisplay]? {
        var displays: [ConnectedDisplay] = []
        var mark = mac.sleepMark
        var quietSince = mac.awake
        var wasAsleep = mac.isAsleep
        while true {
            for reading in readings(like: saved) {
                let now = (reading.displays ?? []).map { $0.completed(from: displays) }
                if now.physical.isEmpty || now.arrangement != displays.arrangement { quietSince = mac.awake }
                displays = now
            }
            if wasAsleep && !mac.isAsleep || mac.hasSlept(since: mark) { end = mac.awake + limits.waking }
            wasAsleep = mac.isAsleep
            if mac.isAsleep || mac.hasSlept(since: mark) { (mark, quietSince) = (mac.sleepMark, mac.awake) }
            let isAsSaved = saved.displays.allSatisfy { display in
                displays.contains { $0.key == display.key && $0.frame == display.frame }
            } && !displays.contains(where: \.hasParkingNumbers)
            if mac.awake - quietSince >= (isAsSaved ? limits.steady : limits.missing) { return displays }
            guard mac.awake < end else { return nil }
            mac.wait(limits.pause)
        }
    }

    /// If the saved displays had an identifier twice, a display that has it now is still one of two. If only one
    /// had it, and two have it now, the one in the saved place is the same.
    private func readings(like saved: SavedWindows) -> [DisplayReading] {
        let shared = Set(saved.displays.compactMap(\.key.sharedKey))
        let places = saved.displays.map { (key: $0.key, frame: $0.frame) }
        return mac.readings().map {
            DisplayReading(time: $0.time, displays: $0.displays?.tellingApart(shared).recognizing(places))
        }
    }

    private func move(
        _ windows: inout [Window], of saved: SavedWindows, on displays: [ConnectedDisplay], since mark: SleepMark
    ) {
        chooseTargets(&windows, on: displays.physical, before: saved.displays)
        moveOnce(&windows, since: mark)
        // For a window that changed a moment later.
        moveOnce(&windows, since: mark)
    }

    private func moveOnce(_ windows: inout [Window], since mark: SleepMark) {
        for index in windows.indices where !mac.hasSlept(since: mark) {
            let saved = windows[index].saved
            // The owner can have hidden or minimized it while the others returned.
            windows[index].state = mac.state(of: saved)
            guard case .open(let frame) = windows[index].state, let target = windows[index].target,
                !frame.isWithinOnePoint(of: target)
            else { continue }
            windows[index].wasAsked = true
            do {
                try mac.put(saved.number, at: target, limits: limits) { mac.state(of: saved).isOpen }
            } catch { windows[index].state = .noAnswer }
        }
        mac.wait(limits.lastLookPause)
    }

    /// The same rule as at the end of a test: a window follows its display, and goes to the main
    /// display if its place is gone.
    private func chooseTargets(_ windows: inout [Window], on displays: [ConnectedDisplay], before: [SavedWindows.Display]) {
        let visible = mac.usableDisplays(displays)
        guard let main = visible.target else { return }
        var placement = Placement(area: main.usable)
        for index in windows.indices {
            let original = windows[index].saved.frame
            windows[index].target = placement.place(original.size)
            guard let home = windows[index].home, let now = displays.first(where: { $0.key == home.key })
            else { continue }
            let place = original.following(home.frame, to: now.frame)
            let isAllShown = mac.isShown(
                place, on: displays, asMuchAs: original, on: before.map { ($0.key, $0.frame) })
            if now.frame == home.frame || visible.reach(place), isAllShown { windows[index].target = place }
        }
    }

    // MARK: Report

    private func report(_ windows: [Window], _ saved: SavedWindows, _ displays: [ConnectedDisplay]) -> ParkingReport {
        var lines = ["Windows of the test of \(saved.time.formatted(date: .abbreviated, time: .shortened)):"]
        for window in windows {
            let found = window.found.map { "found \($0)" } ?? "not found"
            lines.append("  \(window.saved.application): \(found). \(text(window))")
        }
        let failed = windows.filter { !$0.isBack }
        if !failed.isEmpty {
            let names = Set(failed.map(\.saved.application)).sorted().joined(separator: ", ")
            lines.append("Not returned: \(names). If a window is out of reach, run \(gatherWindows)")
        }

        var isDone = failed.isEmpty
        let waiting = failed.filter { !$0.state.isGone }
        if waiting.isEmpty {
            if !mac.deleteSaved() {
                lines.append(.savedNotDeleted(mac.savedPath))
                isDone = false
            }
        } else {
            var rest = saved
            rest.windows = waiting.map(\.saved)
            let isSaved = (try? rest.encoded()).map(mac.save) ?? false
            if !isSaved {
                lines.append("The saved positions could not be updated, so the next restore would return every window again.")
            }
            let names = Set(waiting.map(\.saved.application)).sorted().joined(separator: ", ")
            lines.append(
                "Still saved: \(names). Run parktest restore again. If nothing else helps, quit the application "
                    + "first. Until then, no other test can start.")
        }

        let moved = saved.displays.filter { display in !displays.contains { $0.key == display.key && $0.frame == display.frame } }
        for display in moved {
            let now = displays.first { $0.key == display.key }.map { "is now \($0.frame.text)" } ?? "is not connected"
            lines.append("\(display.name) \(now). Before the test it was \(display.frame.text).")
        }
        lines.append(
            moved.isEmpty
                ? "Every physical display is where it was before the test."
                : "parktest restore moves no display. If you did not change this yourself, correct it in System Settings > Displays.")
        let isParkingLeft = displays.contains(where: \.hasParkingNumbers)
        if isParkingLeft { lines.append("The parking display is still there.") }
        return ParkingReport(lines: lines, status: isDone && moved.isEmpty && !isParkingLeft ? 0 : 1)
    }

    private func text(_ window: Window) -> String {
        let result = window.wasAsked ? "It may not be in its place" : "It was not moved"
        switch window.state {
        case .noAnswer: return "The application did not answer"
        case .noPlace: return "\(result), because \(String.noPlaceGiven)"
        case .gone: return "This window no longer exists"
        case .notShown: return "\(result), because \(String.notShown). Show it first"
        case .notReported:
            return "\(String.notReported). \(result). Switch to its Space first, or quit the application if "
                + "you closed the window"
        case .open(let frame):
            guard window.isBack else { return "It did not go back, and is \(frame.text)" }
            return frame.isWithinOnePoint(of: window.saved.frame)
                ? "Now in its original place, \(frame.text)"
                : "Its display changed, so it is now \(frame.text). Its original place is not saved any more"
        }
    }
}

extension [ConnectedDisplay] {
    func nameShowingMost(of window: CGRect) -> String { showingMost(of: window).map { "on \($0.name)" } ?? "on no display" }
}
