import CoreGraphics
import TestAppCore

/// A trial with a test application, and what it measured.
struct AppTrial: Sendable {
    let kind: TestAppKind
    var fight: Fight?
    var reopening: Reopening?
    /// What could not be cleaned up.
    var leftovers: [String] = []
}

/// The middle steps of `parktest fights-back` and `parktest reopens`.
extension ParkingTest {
    // MARK: Starting and closing

    func openTestApp(_ kind: TestAppKind, on displays: [ConnectedDisplay]) throws(Stop) -> ChosenWindow {
        let home = displays.first(where: \.isMain) ?? displays[0]
        guard let number = try startTestApp(kind, at: startingPlace(on: home)), let status = mac.testApp,
            let frame = mac.frame(of: number)
        else { throw .appNotOpened(application: kind.name) }
        guard home.frame.contains(frame) else { throw .windowNotOpened(display: home.name) }

        // Only a window that this application reports as its own is ever moved.
        let application = Application(
            pid: status.pid, name: kind.name, bundleID: kind.bundleID, isHidden: false, isBackground: false)
        let windows: [AppWindow]
        do { windows = try mac.windows(of: application) } catch { throw .noAnswer(application: kind.name) }
        guard windows.contains(where: { $0.id == number && $0.kind == .ordinary }) else {
            throw .appNotOpened(application: kind.name)
        }
        return ChosenWindow(number: number, pid: status.pid, application: kind.name, frame: frame)
    }

    /// Gives the number of its window. Nil if it did not open one in time.
    private func startTestApp(
        _ kind: TestAppKind, at frame: CGRect, watching place: ParkingPlace? = nil, look: () -> Void = {}
    ) throws(Stop) -> Int? {
        let numbers = [frame.minX, frame.minY, frame.width, frame.height].map { "\(Int($0.rounded()))" }
        guard mac.startTestApp(kind, ["--frame", numbers.joined(separator: ",")]) else { return nil }
        _ = try wait(within: limits.opening, watching: place) {
            look()
            return mac.testApp?.window != nil || mac.testApp?.end != nil
        }
        return mac.testApp?.end == nil ? mac.testApp?.window : nil
    }

    /// Runs on every way out, before the parking display is removed.
    func closeTestApp() {
        guard let kind = appTrial?.kind else { return }
        if appTrial?.fight != nil, let window = testWindow { finishFight(window) }
        if let status = mac.testApp, status.end == nil {
            mac.killTestApp()
            let end = mac.awake + limits.closing
            while mac.testApp?.end == nil, mac.awake < end { mac.wait(limits.look) }
            if mac.testApp?.end == nil {
                appTrial?.leftovers.append("\(kind.name) is still running. Force-quit it.")
            }
        }
        if kind == .reopener, !mac.forgetSavedPosition() {
            appTrial?.leftovers.append(
                "The position that \(kind.name) saved could not be deleted. Run defaults delete \(kind.bundleID) "
                    + "\"\(TestAppKind.savedFrameKey)\"")
        }
    }

    /// Checks the displays and the request to stop all the while.
    private func wait(
        within limit: Duration, watching place: ParkingPlace?, until isDone: () -> Bool
    ) throws(Stop) -> Bool {
        let end = mac.awake + limit
        while true {
            if let place { try checkOnce(at: place) } else if mac.stopWasRequested { throw .requested }
            if isDone() { return true }
            guard mac.awake < end else { return false }
            mac.wait(limits.look)
        }
    }

    private func currentFrame(of window: ChosenWindow) throws(Stop) -> CGRect {
        guard let frame = mac.frame(of: window.number) else { throw .windowClosed(application: window.application) }
        return frame
    }

    private func move(_ window: ChosenWindow, to target: CGPoint) throws(Stop) {
        do { try mac.setPosition(target, of: window.number) } catch {
            throw .noAnswer(application: window.application)
        }
    }

    // MARK: A window that fights back

    func fight(_ window: ChosenWindow, at place: ParkingPlace) throws(Stop) {
        mac.say(
            "Moving the test window to the parking display, up to \(limits.fightMoves.times("time")) in "
                + "\(limits.fightTime.plainText). Press Ctrl-C to stop.")
        let target = parkingCorner(at: place)
        var fight = Fight(
            start: mac.now, mostMoves: limits.fightMoves, longest: limits.fightTime,
            countAtStart: mac.testApp?.returns ?? 0, target: target)
        defer {
            fight.ended = mac.now
            appTrial?.fight = fight
        }
        while fight.mayMove(at: mac.now) {
            try checkOnce(at: place)
            // The check can have waited for the displays.
            guard fight.mayMove(at: mac.now) else { break }
            fight.begin(from: try currentFrame(of: window), count: mac.testApp?.returns ?? 0, at: mac.now)
            try move(window, to: target)
            while true {
                try checkOnce(at: place)
                let frame = try currentFrame(of: window)
                let isOver = fight.isOver(
                    at: frame, count: mac.testApp?.returns ?? 0, now: mac.now, arriving: limits.arriving)
                if isOver || mac.now >= fight.end { break }
                mac.wait(limits.look)
            }
        }
    }

    private func finishFight(_ window: ChosenWindow) {
        // The last line that Test Fighter prints can be on its way.
        mac.wait(limits.lastOutput)
        let displays = observe()
        let final = mac.frame(of: window.number)
        appTrial?.fight?.final = final
        appTrial?.fight?.finalDisplay = final.flatMap(displays.showingMost)
        appTrial?.fight?.count = mac.testApp?.returns ?? 0
    }

    // MARK: An application that reopens

    func reopen(_ window: ChosenWindow, at place: ParkingPlace) throws(Stop) {
        mac.say("Hiding, quitting and reopening \(window.application). Press Ctrl-C to stop.")
        appTrial?.reopening = Reopening()
        try checkOnce(at: place)
        try move(window, to: parkingCorner(at: place))
        _ = try wait(within: limits.arriving, watching: place) { noteHiding(window) }
        // macOS or the application can still change its place.
        _ = try wait(within: limits.resting, watching: place) {
            noteHiding(window)
            return false
        }
        _ = try currentFrame(of: window)
        guard noteHiding(window) else {
            appTrial?.reopening?.quit = .notHidden
            throw .notHidden(application: window.application)
        }

        let asked = mac.now
        appTrial?.reopening?.quit = .asked
        mac.quitTestApp()
        guard try wait(within: limits.quitting, watching: place, until: { mac.testApp?.end != nil }),
            mac.testApp?.end == .normal
        else {
            appTrial?.reopening?.quit = .failed
            throw .didNotQuit(application: window.application)
        }
        appTrial?.reopening?.quit = .finished(after: mac.now - asked)

        guard let kind = appTrial?.kind,
            let number = try startTestApp(kind, at: window.frame, watching: place, look: noteOpening)
        else { throw .didNotReopen(application: window.application) }
        let opened = ChosenWindow(
            number: number, pid: mac.testApp?.pid ?? window.pid, application: window.application, frame: window.frame)
        let start = mac.now
        while true {
            try checkOnce(at: place)
            let frame = try currentFrame(of: opened)
            appTrial?.reopening?.note(frame, on: last, at: mac.now, isReported: true)
            guard mac.now - start < limits.resting else { return }
            mac.wait(limits.look)
        }
    }

    /// The application reports its window only once that has stayed in one place for a while. Until
    /// then, the window is found in the list of macOS.
    private func noteOpening() {
        guard let status = mac.testApp else { return }
        appTrial?.reopening?.foundPosition = status.foundPosition
        guard status.window == nil else { return }
        for window in mac.listedWindows() ?? [] where window.pid == status.pid && window.looksReal {
            appTrial?.reopening?.note(window.frame, on: last, at: mac.now, isReported: false)
        }
    }

    /// Whether it is wholly on the parking display, with no part on a physical one.
    @discardableResult
    private func noteHiding(_ window: ChosenWindow) -> Bool {
        guard let frame = mac.frame(of: window.number), let parking else { return false }
        appTrial?.reopening?.hiddenAt = Reopening.Place(frame, on: last)
        return parking.frame.contains(frame) && !last.physical.contains { $0.frame.covers(frame) }
    }
}
