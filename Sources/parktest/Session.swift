import AppKit
import CVirtualDisplay
import OmniparkCore

/// One test: create the parking display, park windows, watch, return them, remove the display.
@MainActor
final class Session {
    /// How long to watch without `--hold`.
    static let baseWatch = 20.0

    private let options: ParkCommand.Options
    private let folders: Folders
    private let reporter: Reporter
    private let before: [DisplayState]
    private var subjects: [any Subject] = []
    private var findings = Findings()
    private var display: OPVirtualDisplay?
    /// Windows that may have left their place, recorded before each move.
    private var touched: Set<UInt32> = []
    private var isCleaningUp = false
    private var gate: SettleGate

    init(options: ParkCommand.Options, folders: Folders, reporter: Reporter, before: [DisplayState]) {
        (self.options, self.folders, self.reporter, self.before) = (options, folders, reporter, before)
        gate = SettleGate(before: before)
    }

    func run(prepare: () throws -> [any Subject]) -> Int32 {
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Parking test")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        for state in before { reporter.say("  \(state.summary)") }
        var others: [UInt32: ServerWindow] = [:]
        var failure: String?
        do {
            subjects = try prepare()
            findings.windows = subjects.map { .init(label: $0.label, original: $0.original) }
            others = otherWindows()
            try createDisplay()
            try placeDisplay()
            try park()
            try watch()
        } catch let stopped as Stopped {
            failure = stopped.reason
        } catch {
            failure = "Unexpected problem: \(error)"
        }
        if let failure { reporter.say("STOPPING: \(failure)") }
        cleanUp(others: others)
        let isGood = failure == nil && findings.isGood
        reporter.say("")
        for line in findings.lines { reporter.say(line) }
        if let failure { reporter.say("The test ended early: \(failure)") }
        if let url = reporter.url { puts("\nResults log: \(url.path)") }
        return isGood ? 0 : 1
    }

    // MARK: Steps

    private func createDisplay() throws {
        try pump(0.1)
        reporter.say("Creating the parking display. Your screens may blink.")
        guard let display = OPVirtualDisplay(name: ParkingIdentity.name, width: UInt32(ParkingIdentity.width),
                                             height: UInt32(ParkingIdentity.height), vendor: ParkingIdentity.vendor,
                                             product: ParkingIdentity.product, serial: ParkingIdentity.serial) else {
            throw Stopped(reason: "macOS refused to create the virtual display.")
        }
        self.display = display
        var waited = 0.0, damage = SettleWatch(settle: 3)
        while true {
            let live = LiveDisplays.current()
            if live.parking != nil { break }
            // For example, macOS may mirror a physical display instead of adding a separate one.
            let changes = DisplayChange.between(before, live.states).filter { !$0.isMoveOnly }
            if damage.observe(problem: !changes.isEmpty, asleep: false, now: ProcessInfo.processInfo.systemUptime) == .lasting {
                record(changes)
                throw Stopped(reason: "A physical display changed: \(text(changes)). Nothing was moved.")
            }
            if waited >= 60 {
                throw Stopped(reason: "The display was created, but macOS left it offline or mirrored. Nothing was moved. "
                    + "Report this instead of running the test again and again.")
            }
            if waited == 5 {
                reporter.say("macOS has not turned the new display on yet. Open Control Center > Screen Mirroring. If it asks about "
                    + "\"\(ParkingIdentity.name)\", choose to use it as an extended (separate) display. Waiting up to a minute.")
            }
            try pump(0.5)
            waited += 0.5
        }
        try pump(2)
        let live = LiveDisplays.current()
        guard live.parkingID == display.displayID else { throw Stopped(reason: "The new display does not have the expected identity.") }
        if live.parkingScale != 2 { reporter.say("Note: the display is not 2x. Its scale is \(live.parkingScale ?? 0).") }

        let changes = DisplayChange.between(before, live.states)
        guard !changes.isEmpty else { return }
        record(changes)
        guard changes.allSatisfy(\.isMoveOnly) else { throw Stopped(reason: "A physical display changed: \(text(changes)).") }
        guard options.putBack else {
            throw Stopped(reason: "macOS shifted your displays to make room: \(text(changes)). No window was moved. "
                + "To let parktest put them back in the same step that moves its own display to the corner, add --put-back.")
        }
        reporter.say("macOS shifted your displays: \(text(changes)). Putting them back now.")
    }

    private func placeDisplay() throws {
        let live = LiveDisplays.current()
        guard let id = live.parkingID, live.parking != nil, let origin = ParkingSpot.origin(physical: before.map(\.bounds)) else {
            throw Stopped(reason: "The parking display disappeared before it was placed.")
        }
        var origins = [id: origin]
        if options.putBack {
            let old = Dictionary(before.map { ($0.uuid, $0.bounds.origin) }, uniquingKeysWith: { a, _ in a })
            for display in live.physical { origins[display.id] = old[display.state.uuid] }
        }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else {
            throw Stopped(reason: "macOS did not allow the parking display to be placed.")
        }
        for (id, point) in origins where CGConfigureDisplayOrigin(configuration, id, Int32(point.x), Int32(point.y)) != .success {
            CGCancelDisplayConfiguration(configuration)
            throw Stopped(reason: "macOS rejected the position for the parking display.")
        }
        // App-only: macOS forgets this placement when parktest ends.
        guard CGCompleteDisplayConfiguration(configuration, .forAppOnly) == .success else {
            throw Stopped(reason: "macOS did not apply the position for the parking display.")
        }
        try pump(2)
        let placed = LiveDisplays.current()
        let changes = DisplayChange.between(before, placed.states)
        guard changes.isEmpty else {
            record(changes)
            throw Stopped(reason: "A physical display is not where it was: \(text(changes)).")
        }
        guard let parking = placed.parking, ParkingSpot.isIsolated(parking, from: placed.bounds) else {
            throw Stopped(reason: "macOS put the parking display somewhere else: "
                + "\(placed.parking.map(Geometry.describe) ?? "offline"), instead of (\(Int(origin.x)), \(Int(origin.y))).")
        }
        reporter.say("The parking display is at \(Geometry.describe(parking)). Your physical displays have not changed.")
        observe(placed)
    }

    private func park() throws {
        for (index, subject) in subjects.enumerated() {
            guard let parking = LiveDisplays.current().parking else { throw Stopped(reason: "The parking display disappeared.") }
            touched.insert(subject.id)
            do { _ = try subject.move(to: ParkingSpot.windowOrigin(index: index, parking: parking)) } catch {
                if error as? AXFailure == .unresponsive {
                    findings.windows[index].isUncertain = true
                    throw Stopped(reason: "\(subject.label) stopped answering while its window was being moved. It may still move later.")
                }
                reporter.say("  \(subject.label): \(explain(error))")
            }
            try pump(0.5)
            let live = LiveDisplays.current()
            guard let parking = live.parking, let frame = WindowServer.frame(of: subject.id) else {
                reporter.say("  \(subject.label): cannot be found after the move")
                continue
            }
            findings.windows[index].parked = frame
            findings.windows[index].isHeld = ParkingSpot.holds(frame, parking: parking, physical: live.bounds)
            reporter.say("  \(subject.label): \(Geometry.describe(subject.original)) -> \(Geometry.describe(frame))"
                + (findings.windows[index].isHeld ? "" : "  NOT PARKED"))
        }
    }

    private func watch() throws {
        let seconds = Self.baseWatch + options.holdMinutes * 60
        if options.holdMinutes > 0 { printHoldInstructions() } else { reporter.say("Watching for \(Int(seconds)) seconds. Ctrl-C ends early.") }
        var trouble = SettleWatch(settle: 20)
        var last = findings.windows.map(\.parked)
        var lastChanges: [DisplayChange] = [], wasLost = false
        let start = Date(), startUptime = ProcessInfo.processInfo.systemUptime
        var slept = 0.0, nextStatus = 60.0, saidTimeIsUp = false
        while true {
            try pump(1)
            let uptime = ProcessInfo.processInfo.systemUptime
            let gap = Date().timeIntervalSince(start) - (uptime - startUptime)
            if gap - slept > 5 {
                findings.sleeps += 1
                reporter.say("The Mac slept for about \(Int(gap - slept)) seconds.")
            }
            slept = gap
            findings.watchedSeconds = Int(Date().timeIntervalSince(start))
            guard !Processes.isOmniWMRunning else { throw Stopped(reason: "OmniWM was started.") }

            let live = LiveDisplays.current(), changes = DisplayChange.between(before, live.states)
            observe(live)
            if changes != lastChanges {
                reporter.say(changes.isEmpty ? "The physical displays are back as they were." : "Displays: \(text(changes)).")
                record(changes)
                lastChanges = changes
            }
            let isLost = live.parking == nil
            if isLost != wasLost {
                reporter.say(isLost ? "macOS dropped the parking display." : "The parking display is back.")
                findings.parkingLost = true
                wasLost = isLost
            }
            let list = WindowServer.windows()
            for (index, subject) in subjects.enumerated() where list != nil && findings.windows[index].parked != nil {
                let now = list?.first { $0.id == subject.id }?.bounds
                if let a = last[index], let b = now, Geometry.isClose(a, b) { continue }
                if last[index] == nil, now == nil { continue }
                findings.windows[index].wandered = true
                reporter.say("  \(subject.label) \(now.map { "is now at \(Geometry.describe($0))" } ?? "was closed")")
                last[index] = now
            }
            let isMisplaced = live.parking.map { !ParkingSpot.isIsolated($0, from: live.bounds) } ?? true
            if trouble.observe(problem: !changes.isEmpty || isMisplaced, asleep: LiveDisplays.isAsleep, now: uptime) == .lasting {
                throw Stopped(reason: changes.isEmpty ? "The parking display went away or moved, and stayed that way for 20 seconds."
                    : "The physical displays changed and stayed that way for 20 seconds: \(text(changes)).")
            }
            let elapsed = Date().timeIntervalSince(start)
            // The time can run out while the Mac sleeps. Moving windows before the displays are back would lose them.
            if gate.mayEndWatch(elapsed: elapsed, of: seconds) { return }
            if elapsed >= seconds {
                if !saidTimeIsUp { reporter.say("The time is up. Waiting until the displays are awake and settled.") }
                saidTimeIsUp = true
            } else if elapsed >= nextStatus {
                puts("  \(max(0, Int((seconds - elapsed) / 60))) minutes left. Ctrl-C ends early.")
                fflush(stdout)
                nextStatus = elapsed + 60
            }
        }
    }

    private func printHoldInstructions() {
        reporter.say("""

            HOLDING for \(options.holdMinutes.formatted()) minutes. Leave this terminal open. Now you can:
              - Sleep test: Apple menu > Sleep. Wait 30 seconds, wake the Mac, sign in, and wait another 30 seconds.
              - Kill test (parktest apps only): in another terminal window run
                    pkill -9 -x parktest
                then look where the windows went, and run
                    parktest restore
              - End now: press Ctrl-C here. The windows come back first, then the display is removed.
            If anything goes wrong, end parktest and run gather-windows.

            """)
    }

    // MARK: Cleanup

    private func cleanUp(others: [UInt32: ServerWindow]) {
        isCleaningUp = true
        if display != nil {
            if !touched.isEmpty {
                waitForDisplays()
                reporter.say("Returning the windows.")
                returnWindows { self.touched.contains($0.id) }
            }
            reporter.say("Removing the parking display.")
            display?.remove()
            display = nil
            // The second condition waits for macOS to undo any shift it made.
            wait(upTo: 10) {
                let live = LiveDisplays.current()
                return live.parkingID == nil && DisplayChange.between(self.before, live.states).isEmpty
            }
            try? pump(1)
            if LiveDisplays.current().parkingID != nil {
                reporter.say("macOS still lists the parking display. It goes away when parktest ends. Run \"parktest plan\" to check.")
            }
            // Displays may have shifted when it went away, so check every window, including any that was never parked.
            returnWindows { _ in true }
        }
        let changes = DisplayChange.between(before, LiveDisplays.current().states)
        findings.displaysDifferAtEnd = !changes.isEmpty
        if !changes.isEmpty {
            record(changes)
            reporter.say("Physical displays differ from the start: \(text(changes)). Run \"parktest plan\" once parktest has ended. "
                + "If it still says so, check System Settings > Displays.")
        }
        let list = WindowServer.windows(), live = LiveDisplays.current()
        let frames = Dictionary((list ?? []).map { ($0.id, $0.bounds) }, uniquingKeysWith: { a, _ in a })
        findings.isWindowListKnown = list != nil
        for (index, subject) in subjects.enumerated() {
            let final = frames[subject.id]
            findings.windows[index].final = final
            findings.windows[index].isFinalReachable = final.map {
                Reachability.isReachable($0, usable: live.usable, parking: live.parking)
            } ?? false
        }
        reportOthers(others, now: frames)

        if folders.frames.exists {
            if findings.canForgetPositions { try? folders.frames.remove() } else {
                reporter.say("Not every window is confirmed to be back in its place, so the saved positions are kept. "
                    + "Run \"parktest restore\" to try again, or gather-windows if you cannot reach a window.")
            }
        }
        for case let own as OwnWindow in subjects { own.close() }
    }

    /// Waits until the displays are awake and settled, for up to a minute of time awake.
    private func waitForDisplays() {
        observe(LiveDisplays.current())
        guard !gate.isSettled else { return }
        reporter.say("Waiting for the displays to settle before moving windows.")
        wait(upTo: 60) {
            self.observe(LiveDisplays.current())
            return self.gate.isSettled
        }
        if !gate.isSettled { reporter.say("The displays are still asleep or changing. Going ahead.") }
    }

    private func observe(_ live: LiveDisplays) {
        gate.observe(live.states, asleep: LiveDisplays.isAsleep, uptime: ProcessInfo.processInfo.systemUptime,
                     wall: Date().timeIntervalSinceReferenceDate)
    }

    private func returnWindows(where include: (any Subject) -> Bool) {
        for (index, subject) in subjects.enumerated() where include(subject) {
            let live = LiveDisplays.current()
            let step = ReturnRules.step(original: subject.original, now: .init(id: subject.id, in: WindowServer.windows()),
                                        isUncertain: findings.windows[index].isUncertain, index: index, usable: live.usable,
                                        parking: live.parking, area: live.destination)
            do {
                switch step {
                case .nothing: continue
                case .putBack:
                    if try !subject.putBack() { reporter.say("  \(subject.label): did not return exactly") }
                case let .place(frame):
                    let arrived = try subject.place(frame)
                    reporter.say("  \(subject.label): its original place is not on a display any more. "
                        + (arrived ? "Moved to \(Geometry.describe(frame)) instead" : "It could not be moved to another one"))
                }
                // It answered, and applications handle requests in order, so no earlier move is still waiting.
                findings.windows[index].isUncertain = false
            } catch {
                if error as? AXFailure == .unresponsive { findings.windows[index].isUncertain = true }
                reporter.say("  \(subject.label): \(explain(error))")
            }
        }
        try? pump(0.5)
    }

    private func otherWindows() -> [UInt32: ServerWindow] {
        let own = Set(subjects.map(\.id))
        return Dictionary((WindowServer.windows() ?? []).filter { $0.isOnScreen && !own.contains($0.id) }.map { ($0.id, $0) },
                          uniquingKeysWith: { a, _ in a })
    }

    private func reportOthers(_ others: [UInt32: ServerWindow], now: [UInt32: CGRect]) {
        let moved = others.values.filter { w in now[w.id].map { !Geometry.isClose($0, w.bounds) } ?? false }
        guard !moved.isEmpty else { return }
        let owners = Set(moved.map(\.owner)).sorted().joined(separator: ", ")
        reporter.say("\(moved.count) window(s) outside the test also changed position or size (\(owners)). "
            + "If you did not do that yourself, the new display did.")
    }

    // MARK: Helpers

    /// Lets macOS deliver display changes, window events and signals. Throws if a signal arrived, except during cleanup.
    private func pump(_ seconds: Double) throws {
        let end = Date(timeIntervalSinceNow: seconds)
        repeat {
            while let event = NSApp.nextEvent(matching: .any, until: min(end, Date(timeIntervalSinceNow: 0.05)), inMode: .default,
                                              dequeue: true) { NSApp.sendEvent(event) }
            if !isCleaningUp, let signal = Signals.received { throw Stopped(reason: "Stopped by \(signal).") }
        } while Date() < end
    }

    /// Counts only time awake.
    private func wait(upTo seconds: Double, until condition: () -> Bool) {
        let end = ProcessInfo.processInfo.systemUptime + seconds
        while !condition(), ProcessInfo.processInfo.systemUptime < end { try? pump(0.25) }
    }

    private func record(_ changes: [DisplayChange]) {
        for change in changes.map(\.summary) where !findings.displayChanges.contains(change) { findings.displayChanges.append(change) }
    }

    private func text(_ changes: [DisplayChange]) -> String { changes.map(\.summary).joined(separator: "; ") }
}

func explain(_ error: any Error) -> String {
    switch error as? AXFailure {
    case .unresponsive?: "the application is not responding"
    case let .refused(code)?: "the application refused (Accessibility error \(code))"
    case nil: "\(error)"
    }
}
