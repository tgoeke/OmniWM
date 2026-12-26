import CoreGraphics
import Foundation
import OmniSpaceParkSettings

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
        /// When it was last seen in its place, before the displays changed or the Mac slept.
        var inPlaceAt: Duration?
        /// The owner moved it once it was back. It is then left there, but stays saved.
        var isTaken = false
        var selfMoves = SelfMoves()
        /// It kept moving itself and can stay where it is, so its place is not saved any more.
        var canStay = false
        var isSettled: Bool { isBack || canStay }
        /// Nothing asks it to return any more.
        var isLeftAlone: Bool { isTaken || selfMoves.isGivenUp }
    }

    private let mac: any ParkingMac
    private let file: SettingsFile
    private let limits: ParkingLimits
    private let managers: SeenManagers

    /// Every window manager that ran at a look during this run, even if it has quit since. It can have moved windows.
    @MainActor
    private final class SeenManagers {
        private let mac: any ParkingMac
        private var seen: [WindowManager] = []
        init(_ mac: any ParkingMac) { self.mac = mac }

        func look() -> [WindowManager] {
            seen += mac.runningWindowManagers.filter { !seen.contains($0) }
            return seen
        }
    }

    /// With a bad settings file, it says what is wrong and uses the defaults.
    public init(on mac: any ParkingMac, settings file: SettingsFile) {
        self.mac = mac
        self.file = file
        managers = SeenManagers(mac)
        limits = ParkingLimits(file.settings)
    }

    private var gatherWindows: String { mac.gatherWindows ?? "gather-windows" }

    public func run() -> ParkingReport {
        if let problem = file.problem { mac.say(problem + "\nThe defaults are used.") }
        if let problem = mac.lockProblem() { return stopped([problem]) }
        // In this order, so that a file that is set aside meanwhile is seen at least once. Both before this run sets
        // one aside itself.
        let file = SavedFile(on: mac)
        let earlier = EarlierFiles(on: mac)
        let report = run(file, after: earlier)
        // A window of an earlier file can still be out of its place, although this run went well.
        let isAllDone = earlier.areAllReturned && earlier.problem == nil
        return report.adding(
            earlier.lines(savedPath: mac.savedPath, gatherWindows: gatherWindows),
            status: report.status == 0 && !isAllDone ? 1 : nil)
    }

    private func run(_ file: SavedFile, after earlier: EarlierFiles) -> ParkingReport {
        let saved: SavedWindows
        switch file {
        case .none: return nothingSaved(after: earlier)
        case .unreadable, .otherVersion:
            return stopped((file.reasonToStay(at: mac.savedPath) ?? []) + ["If a window is out of reach, run \(gatherWindows)"])
        case .damaged: return setAside(.savedDamaged)
        case .windows(let windows): saved = windows
        }
        guard let isOutdated = saved.isFromBeforeRestart(mac.macStart) else { return kept([.macStartUnknown]) }
        if isOutdated { return setAside(.savedBeforeRestart) }
        guard saved.needsRestoring else {
            if mac.mayBeOpen(saved) { return stopped([.testWindowOpen]) }
            let line = "The last test hid only test windows, which closed with it."
            return mac.deletionProblem().map { ParkingReport(lines: [line, $0], status: 1) } ?? nothingSaved(after: earlier, line)
        }

        var problems = mac.accessProblems
        problems += managers.look().map(String.isRunning)
        guard problems.isEmpty else { return kept(problems) }
        // Without a list, every window would seem to be closed.
        guard mac.listedWindows() != nil else { return kept(["macOS gave no window list."]) }
        return restore(saved).adding(self.file.settings.changes(for: .parktest))
    }

    // MARK: Nothing is moved

    private func stopped(_ lines: [String]) -> ParkingReport {
        ParkingReport(lines: lines + ["No window was moved."], status: 2)
    }

    private func kept(_ lines: [String]) -> ParkingReport { stopped(lines + ["The saved positions were kept."]) }

    /// Says that there is nothing to restore only if that is true. The other files are named after this.
    private func nothingSaved(after earlier: EarlierFiles, _ reason: String? = nil) -> ParkingReport {
        guard earlier.areAllReturned, earlier.problem == nil else {
            return ParkingReport(
                lines: [reason ?? "No current positions are saved."], status: earlier.areAllReturned ? 2 : 1)
        }
        let line = "No \(earlier.outdated.isEmpty ? "" : "current ")positions are saved, so there is nothing to restore."
        return ParkingReport(lines: [reason.map { "\($0) There is nothing to restore." } ?? line], status: 0)
    }

    private func setAside(_ reason: String) -> ParkingReport {
        let (change, path) = mac.setSavedAside()
        let result = switch change {
        case .done: "The file was set aside, so the next test can start: \(path)"
        case .failed: "The file could not be set aside. Move it to another folder before the next test: \(path)"
        case .replaced: String.savedReplaced(path)
        }
        return stopped([
            reason, result,
            "Put the windows back by hand. If one is out of reach, run \(gatherWindows)",
        ])
    }

    // MARK: Returning

    private func restore(_ saved: SavedWindows) -> ParkingReport {
        for window in saved.windows { mac.note(.known(window.number, application: window.application, pid: window.pid)) }
        mac.say("Waiting until the displays are steady.")
        var end = mac.awake + limits.waking
        // macOS says nothing about when it removed the parking display, so the time counts from now at the earliest.
        var parkingEnd = mac.awake
        guard var displays = steadyDisplays(like: saved, until: &end, parkingEnd: &parkingEnd) else {
            return kept(["The displays did not become steady within \(limits.waking.plainText), or macOS listed none."])
        }
        // Somebody can have opened one during the wait.
        let openedEarly = managers.look()
        guard openedEarly.isEmpty else { return kept(openedEarly.map(String.isRunning)) }
        var mark = mac.sleepMark
        var silent = SilentApplications(request: limits.request)
        var windows = saved.windows.map { window in
            let state = mac.state(of: window, skipping: &silent)
            return Window(
                saved: window, home: saved.home(of: window),
                found: state.frame.map { "\($0.text), \(displays.nameShowingMost(of: $0))" }, state: state)
        }
        while true {
            move(&windows, of: saved, on: displays, since: mark)
            let start = mac.awake
            let wasUnchanged = isUnchanged(displays, like: saved) && watchForLateMoves(
                &windows, of: saved, on: displays, since: mark, until: parkingEnd + limits.movingLate)
            if wasUnchanged { returnRestless(&windows, since: mark) { mac.lastInput.map { $0 < start } ?? true } }
            if let report = stoppedByManager() { return report }
            if isUnchanged(displays, like: saved), wasUnchanged, !mac.hasSlept(since: mark) { break }
            // The places were chosen for other displays. After sleep, these get the whole time again.
            if mac.hasSlept(since: mark) { end = mac.awake + limits.waking }
            // Windows can follow displays late too.
            parkingEnd = mac.awake
            guard let now = steadyDisplays(like: saved, until: &end, parkingEnd: &parkingEnd) else {
                return ParkingReport(
                    lines: [
                        "The displays kept changing, so the windows may not be in their place.",
                        "The saved positions were kept. Run parktest restore again.",
                    ], status: 1)
            }
            (displays, mark) = (now, mac.sleepMark)
            for index in windows.indices {
                windows[index].inPlaceAt = nil
                windows[index].selfMoves = SelfMoves()
            }
        }

        let visible = mac.usableDisplays(displays.physical)
        silent = SilentApplications(request: limits.request)
        // Only a window that its application reports can be back. Any other one may be closed but kept.
        func judge(_ index: Int, _ state: WindowState) {
            (windows[index].state, windows[index].isBack, windows[index].canStay) = (state, false, false)
            guard case .open(let frame) = state else { return }
            windows[index].isBack =
                windows[index].target.map(frame.isWithinOnePoint) == true && visible.haveInView(frame)
            windows[index].canStay =
                !windows[index].isBack && windows[index].selfMoves.isGivenUp && mac.canStay(frame, on: displays.physical)
        }
        func look(at index: Int) { judge(index, mac.state(of: windows[index].saved, skipping: &silent)) }
        let open = windows.indices.filter { !windows[$0].state.isGone }
        for index in windows.indices { look(at: index) }
        // The saved place of a closed window is deleted, so one look is not enough.
        let closed = open.filter { windows[$0].state.isGone }
        if !closed.isEmpty {
            mac.wait(limits.lastLookPause)
            // One that was back can have moved during the pause, and its saved place would be deleted too.
            let back = windows.indices.filter { windows[$0].isSettled }
            for index in closed + back { look(at: index) }
            // These seem closed for the first time.
            for index in back where windows[index].state.isGone { windows[index].state = .noPlace }
        }
        // Slow applications can make this take long, and then the first windows can have moved again.
        let listed = mac.listedWindows() ?? []
        for index in windows.indices where windows[index].isSettled {
            let now = listed.first { $0.number == windows[index].saved.number && $0.pid == windows[index].saved.pid }?.frame
            judge(index, now.map(WindowState.open) ?? .noPlace)
        }
        for window in windows {
            mac.note(.ended(window.saved.number, window.isBack ? .back : window.canStay ? .left : window.state.asEnd))
        }
        // Otherwise a window can be back where it belonged before, and its saved place would be deleted.
        guard isUnchanged(displays, like: saved), !mac.hasSlept(since: mark) else {
            return ParkingReport(
                lines: [
                    "The displays changed or the Mac slept at the end, so the windows may not be in their place.",
                    "The saved positions were kept. Run parktest restore again.",
                ], status: 1)
        }
        return stoppedByManager() ?? report(windows, saved, displays)
    }

    private func stoppedByManager() -> ParkingReport? {
        let opened = managers.look().map(\.rawValue)
        guard !opened.isEmpty else { return nil }
        return ParkingReport(
            lines: [
                "\(opened.joined(separator: " and ")) was opened during restore, so it stopped. The windows may not be in their place.",
                "The saved positions were kept. Quit \(opened.joined(separator: " and ")), and run parktest restore again.",
            ], status: 1)
    }

    /// At every moment since the last look.
    private func isUnchanged(_ displays: [ConnectedDisplay], like saved: SavedWindows) -> Bool {
        readings(like: saved).allSatisfy { reading in
            reading.displays?.map { $0.completed(from: displays) }.arrangement == displays.arrangement
        }
    }

    /// After waking or a crash, displays can vanish, move and return for some seconds. The wait is
    /// longer if they are not as they were saved. Nil if they are not steady in time. The time starts again
    /// when the Mac wakes. `parkingEnd` becomes the last moment when the parking display was still there.
    private func steadyDisplays(
        like saved: SavedWindows, until end: inout Duration, parkingEnd: inout Duration
    ) -> [ConnectedDisplay]? {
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
            if displays.contains(where: \.hasParkingNumbers) { parkingEnd = mac.awake }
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
        moveOnce(&windows, Array(windows.indices), since: mark)
        // For a window that changed a moment later.
        moveOnce(&windows, Array(windows.indices), since: mark)
    }

    /// Only the windows that left by themselves, until each stays or has left too often. After the watch for late
    /// moves, so that they take no time from it.
    private func returnRestless(_ windows: inout [Window], since mark: SleepMark, while mayMove: () -> Bool) {
        var chosen = windows.indices.filter { windows[$0].selfMoves.count > 0 && !windows[$0].isLeftAlone }
        while !chosen.isEmpty {
            let before = windows.map(\.selfMoves.count)
            moveOnce(&windows, chosen, since: mark, while: mayMove)
            chosen = chosen.filter { windows[$0].selfMoves.count > before[$0] && !windows[$0].isLeftAlone }
        }
    }

    private func moveOnce(
        _ windows: inout [Window], _ chosen: [Int], since mark: SleepMark, while mayMove: () -> Bool = { true }
    ) {
        // A window manager can be opened at any time, and both would move the same windows.
        func mayGoOn() -> Bool { managers.look().isEmpty && mayMove() }
        var silent = SilentApplications(request: limits.request)
        // An application that did not answer before comes last, so that it does not hold up the others.
        let turns = chosen.sorted { one, other in
            let isLate = [one, other].map { if case .noAnswer = windows[$0].state { 1 } else { 0 } }
            return (isLate[0], one) < (isLate[1], other)
        }
        for index in turns where !mac.hasSlept(since: mark) && mayGoOn() {
            let saved = windows[index].saved
            // The owner can have hidden or minimized it while the others returned.
            windows[index].state = mac.state(of: saved, skipping: &silent)
            if case .noPlace = windows[index].state {
                mac.wait(limits.pause)
                windows[index].state = mac.state(of: saved, skipping: &silent)
            }
            guard case .open = windows[index].state, let target = windows[index].target else { continue }
            var isInPlace = look(at: &windows[index])
            if isInPlace == nil {
                // macOS can leave out the place for a moment.
                mac.wait(limits.pause)
                isInPlace = look(at: &windows[index])
            }
            guard isInPlace == false, !windows[index].isLeftAlone, mayGoOn(), !mac.hasSlept(since: mark)
            else { continue }
            windows[index].wasAsked = true
            windows[index].selfMoves.forget()
            let start = mac.awake
            do {
                try mac.put(saved.number, at: target, limits: limits, mayAsk: { managers.look().isEmpty }) { mac.state(of: saved).isOpen && mayGoOn() }
                _ = look(at: &windows[index])
            } catch {
                windows[index].state = .noAnswer
                let time = mac.awake - start
                silent.note(saved.pid, after: time, answers: mac.answers(saved.pid))
            }
        }
        mac.wait(limits.lastLookPause)
    }

    /// Whether it is in its place. Nil if macOS gives no place for it, because it was hidden or closed. If it was there before, and
    /// then came a click or a key press, the owner may have moved it.
    private func look(at window: inout Window) -> Bool? {
        let time = mac.awake
        guard let target = window.target, let frame = mac.frame(of: window.saved.number) else { return nil }
        let isBack = frame.isWithinOnePoint(of: target)
        if isBack {
            window.inPlaceAt = time
        } else if !window.selfMoves.isGivenUp, let inPlaceAt = window.inPlaceAt, let input = mac.lastInput, input >= inPlaceAt {
            window.isTaken = true
        }
        if !window.isTaken, window.selfMoves.see(frame, at: time, target: target, most: limits.selfMoves) {
            mac.note(.gaveUp(window.saved.number, times: window.selfMoves.count))
        }
        return isBack
    }

    /// When the parking display goes, macOS moves a window that is not wholly on one display, and that can come
    /// after the window is back. A click or a key press means that the owner may have moved it instead. It is
    /// then left there, but stays saved. False if a display changed meanwhile.
    private func watchForLateMoves(
        _ windows: inout [Window], of saved: SavedWindows, on displays: [ConnectedDisplay], since mark: SleepMark,
        until end: Duration
    ) -> Bool {
        let start = mac.awake
        let edge = windows.indices.filter { index in
            // Not only an open one: while macOS changes to another Space, no application lists its windows.
            guard !windows[index].state.isGone, let target = windows[index].target else { return false }
            return !displays.physical.contains { $0.frame.contains(target) }
        }
        guard !edge.isEmpty, start < end else { return true }
        mac.say("Watching for windows that macOS moves late. Do not touch anything yet.")
        defer { mac.note(.watchEnded) }
        while mac.awake < end, !mac.hasSlept(since: mark), managers.look().isEmpty {
            mac.wait(limits.returnPause)
            guard isUnchanged(displays, like: saved) else { return false }
            // Every window, because the displays can change after the owner moved one.
            mac.note(.lookBegan)
            let misplaced = windows.indices.filter { look(at: &windows[$0]) == false && !windows[$0].isLeftAlone }
            mac.note(.lookEnded(windows: windows.count))
            if edge.contains(where: misplaced.contains) {
                moveOnce(&windows, edge, since: mark) { mac.lastInput.map { $0 < start } ?? true }
            }
        }
        return true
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
            defer { if let target = windows[index].target { mac.note(.wanted(windows[index].saved.number, target)) } }
            guard let home = windows[index].home, let now = displays.first(where: { $0.key == home.key })
            else { continue }
            let place = original.following(home.frame, to: now.frame)
            let isAllShown = mac.isShown(
                place, on: displays, asMuchAs: original, on: before.map { ($0.key, $0.frame) })
            if now.frame == home.frame || visible.haveInView(place), isAllShown { windows[index].target = place }
        }
    }

    // MARK: Report

    private func report(_ windows: [Window], _ saved: SavedWindows, _ displays: [ConnectedDisplay]) -> ParkingReport {
        var lines = ["Windows of the test of \(saved.time.formatted(date: .abbreviated, time: .shortened)):"]
        for window in windows {
            let found = window.found.map { "found \($0)" } ?? "not found"
            lines.append("  \(window.saved.application): \(found). \(text(window))")
        }
        let failed = windows.filter { !$0.isSettled }
        if !failed.isEmpty {
            let names = Set(failed.map(\.saved.application)).sorted().joined(separator: ", ")
            lines.append("Not returned: \(names). If a window is out of reach, run \(gatherWindows)")
        }

        for window in windows where window.canStay {
            guard case .open(let frame) = window.state else { continue }
            lines.append(.leftInView(window.saved.application, window: window.saved.number, times: window.selfMoves.count, at: frame))
        }

        var isDone = failed.isEmpty
        let waiting = failed.filter { !$0.state.isGone }
        if waiting.isEmpty {
            if let problem = mac.deletionProblem() {
                lines.append(problem)
                isDone = false
            }
        } else {
            var rest = saved
            rest.windows = waiting.map(\.saved)
            let change = (try? rest.encoded()).map(mac.save) ?? .failed
            if change == .failed {
                lines.append("The saved positions could not be updated, so the next restore would return every window again.")
            }
            let names = Set(waiting.map(\.saved.application)).sorted().joined(separator: ", ")
            lines.append(
                change == .replaced
                    ? .savedReplaced(mac.savedPath)
                    : "Still saved: \(names). Run parktest restore again. If nothing else helps, quit the application "
                        + "first. That can interrupt its work, such as copying in Finder. Until then, no other test can start.")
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
            if window.selfMoves.isGivenUp, !window.isBack {
                return "It moved away by itself \(window.selfMoves.count.times("time")) after it was back, and is \(frame.text)"
            }
            if window.isTaken { return "It was back, and was then moved during a click or a key press. It was left \(frame.text)" }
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
