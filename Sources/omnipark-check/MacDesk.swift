import AppKit
import ApplicationServices
import CheckCore
import OmniparkSettings
import TestAppCore

/// The Mac that this command runs on.
@MainActor
final class MacDesk: Desk {
    private let gatherWindows: URL
    private let parktest: URL
    private let applications: URL
    private let children: Children
    private let settings: Settings
    private let began = ContinuousClock.now
    private var open: [Int: Child] = [:]
    /// The test applications with several windows.
    private var crowd: [Child] = []
    private var crowdWindows: [Int: AXUIElement] = [:]

    /// Nil if the programs that it needs were not built.
    init?(children: Children, settings: Settings, withParktest: Bool = false) {
        guard let folder = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
        else { return nil }
        gatherWindows = folder.appending(path: "gather-windows")
        parktest = folder.appending(path: "parktest")
        applications = Self.testApplications(near: folder)
        self.children = children
        self.settings = settings
        let programs = (withParktest ? [parktest] : []) + [gatherWindows, Self.program(.windows, in: applications), Self.program(.frozen, in: applications)]
        guard programs.allSatisfy({ FileManager.default.isExecutableFile(atPath: $0.path) }) else { return nil }
        // Without a running NSApplication, AppKit leaves out the menu bars of all displays but the main one.
        NSApplication.shared.setActivationPolicy(.prohibited)
    }

    /// `.build/test-apps`, from the folder inside `.build` where this program was built.
    private static func testApplications(near folder: URL) -> URL {
        var parent = folder
        while parent.path != "/", parent.lastPathComponent != ".build" { parent.deleteLastPathComponent() }
        return parent.appending(path: "test-apps")
    }

    private static func program(_ kind: TestAppKind, in folder: URL) -> URL {
        folder.appending(path: "\(kind.name).app/Contents/MacOS/omnipark-test-\(kind.rawValue)")
    }

    // MARK: Reading

    var isTrusted: Bool { AXIsProcessTrusted() }
    var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }
    var omniWMIsRunning: Bool { isRunning(["com.barut.OmniWM", "com.barut.OmniWM.dev"]) }
    var testApplicationIsRunning: Bool { isRunning(TestAppKind.allCases.map(\.bundleID)) }

    private func isRunning(_ bundleIDs: [String]) -> Bool {
        bundleIDs.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }

    var screens: [Screen] {
        let main = CGMainDisplayID()
        let height = CGDisplayBounds(main).height
        return NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            else { return nil }
            return Screen(
                frame: CGDisplayBounds(id), usable: screen.visibleFrame.flipped(mainDisplayHeight: height),
                isMain: id == main, vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id))
        }
    }

    var displayFrames: [CGRect] { readDisplays() }

    func windows() -> [Window]? { readWindows() }

    /// If macOS refuses to say, the window counts as open, so that nothing is moved.
    func isOpen(_ window: Window) -> Bool {
        NSRunningApplication(processIdentifier: window.pid)?.activationPolicy == .regular
            && isOrderedIn(window.number) != false
    }

    func reportedWindows(of pid: Int32) -> Set<Int>? {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, Float(settings.time(.rescueRequest).inSeconds))
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) {
        case .success: return Set((value as? [AXUIElement] ?? []).compactMap(accessibilityWindowNumber))
        case .noValue, .attributeUnsupported: return []
        default:
            // Many background helpers never answer.
            return NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular ? nil : []
        }
    }

    // MARK: Test windows

    func open(_ kind: TestWindow, at frame: CGRect, title: String) -> Int? {
        let numbers = [frame.minX, frame.minY, frame.width, frame.height].map { "\(Int($0.rounded()))" }
        var arguments = ["--frame", numbers.joined(separator: ",")]
        if kind == .frozen {
            arguments += ["--freeze", "\(settings.count(.checkTimeFrozen))"]
        } else {
            arguments += ["--state", kind.rawValue, "--title", title]
        }
        let program = Self.program(kind == .frozen ? .frozen : .windows, in: applications)
        guard let child = try? children.start(program, arguments) else { return nil }

        let sign = kind == .frozen ? "frozen for " : "opened "
        wait(settings.time(.checkTestWindowOpens)) {
            child.hasEnded || child.output.contains(sign) && child.output.hasSuffix("\n")
        }
        guard !child.hasEnded, child.output.contains(sign), let number = Self.windowNumber(in: child.output) else {
            child.stop()
            return nil
        }
        open[number] = child
        let isInView = kind != .minimized && kind != .hidden
        // macOS may still be drawing the window on its way to the Dock. One that is wholly
        // outside every display may never count as on screen.
        wait(settings.time(isInView ? .checkWindowComesIntoView : .checkWindowLeavesView)) {
            windows()?.first { $0.number == number }?.isOnScreen == isInView
        }
        return number
    }

    private static func windowNumber(in output: String) -> Int? {
        output.split(whereSeparator: \.isWhitespace).first { $0.hasPrefix("window=") }.flatMap { Int($0.dropFirst(7)) }
    }

    func isStillFrozen(_ window: Int) -> Bool {
        guard let child = open[window] else { return false }
        return !child.hasEnded && !child.output.contains("recovered")
    }

    func close(_ windows: [Int]) {
        let closing = windows.compactMap { open.removeValue(forKey: $0) }
        for child in closing { child.stop() }
        for child in closing { child.waitForStop() }
    }

    func closeAll() {
        children.stopAll()
        open = [:]
        (crowd, crowdWindows) = ([], [:])
    }

    // MARK: Running the command

    func gatherWindows(_ arguments: [String], limit: Duration) -> Run {
        CheckCore.Run(gatherWindows, arguments, limit: limit, children: children)
    }

    func say(_ text: String) { show(text) }

    func wait(_ duration: Duration) { wait(duration) { false } }

    /// Lets the run loop work, because AppKit updates displays and applications there.
    private func wait(_ duration: Duration, until done: () -> Bool) {
        let end = Date(timeIntervalSinceNow: duration.inSeconds)
        let pause = settings.time(.checkPauseBetweenLooks).inSeconds
        while Date() < end, !done() { RunLoop.main.run(until: Date(timeIntervalSinceNow: pause)) }
    }
}

// MARK: Many windows

extension MacDesk: CrowdedDesk {
    var wasStopped: Bool { children.areStopped }
    var now: Duration { ContinuousClock.now - began }
    var physicalDisplays: [CGRect] { readDisplays(parking: false) }
    var parkingDisplay: CGRect? { readDisplays(parking: true).first }

    /// The same path as in `parktest`. A test compares the two.
    nonisolated static let savedPositions = URL.applicationSupportDirectory.path + "/omnipark/parktest-positions.json"

    var parktestHasSavedPositions: Bool {
        var about = stat()
        return lstat(Self.savedPositions, &about) == 0
    }

    /// macOS gives the memory of a process of another account only to `ps`, which needs no permission.
    func windowSystemMemory() -> Int? {
        let run = CheckCore.Run(
            URL(filePath: "/bin/ps"), ["-axo", "rss=,comm="], limit: settings.time(.checkMemoryAnswer), children: children)
        return run.ended && run.outputIsComplete ? windowServerMemory(in: run.output) : nil
    }

    func openMany(_ counts: [Int], at frames: [CGRect], title: String) -> [[Int]] {
        let program = Self.program(.windows, in: applications)
        crowd = zip(counts, frames).compactMap { count, frame in
            let numbers = [frame.minX, frame.minY, frame.width, frame.height].map { "\(Int($0.rounded()))" }
            return try? children.start(
                program, ["--count", "\(count)", "--frame", numbers.joined(separator: ","), "--title", title])
        }
        wait(settings.time(.checkManyWindowsOpen)) {
            children.areStopped || zip(crowd, counts).allSatisfy { child, count in
                child.hasEnded || openedWindows(in: child.output).count >= count
            }
        }
        return crowd.map { openedWindows(in: $0.output) }
    }

    func move(_ places: [Int: CGPoint]) -> Bool {
        if !places.keys.allSatisfy({ crowdWindows[$0] != nil }) { findCrowdWindows() }
        for (number, place) in places.sorted(by: { $0.key < $1.key }) {
            guard !children.areStopped, let window = crowdWindows[number] else { return false }
            var place = place
            guard let value = AXValueCreate(.cgPoint, &place) else { return false }
            // Where the window really is, the window list says.
            if AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .cannotComplete { return false }
        }
        return true
    }

    /// Only in the applications that this command started.
    private func findCrowdWindows() {
        let request = Float(settings.time(.rescueRequest).inSeconds)
        for child in crowd where !child.hasEnded {
            let application = AXUIElementCreateApplication(child.pid)
            AXUIElementSetMessagingTimeout(application, request)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success else { continue }
            for window in value as? [AXUIElement] ?? [] {
                AXUIElementSetMessagingTimeout(window, request)
                if let number = accessibilityWindowNumber(window) { crowdWindows[number] = window }
            }
        }
    }

    func parktest(_ arguments: [String], limit: Duration, look: () -> Void) -> ParktestRun {
        ParktestRun(parktest, arguments, limit: limit, settings: settings, children: children) {
            look()
            wait(settings.time(.checkPauseBetweenWindowLists))
        }
    }
}

/// The numbers in the lines that are complete.
func openedWindows(in output: String) -> [Int] {
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
    return lines.filter { $0.hasPrefix("opened ") }.compactMap { line in
        line.split(separator: " ").first { $0.hasPrefix("window=") }.flatMap { Int($0.drop { $0 != "=" }.dropFirst()) }
    }
}

/// In bytes, from lines such as "1096768 /System/Library/.../WindowServer".
func windowServerMemory(in output: String) -> Int? {
    let line = output.split(separator: "\n").first { $0.hasSuffix("/WindowServer") }
    let bytesPerUnit = 1024
    return line.flatMap { $0.split(separator: " ").first }.flatMap { Int($0) }.map { $0 * bytesPerUnit }
}

extension ParktestRun {
    /// Never ends it by force: after `limit`, or after Ctrl-C, it gets time to return the windows. `pause` is
    /// called again and again meanwhile.
    @MainActor
    init(
        _ program: URL, _ arguments: [String], limit: Duration, settings: Settings, children: Children,
        pause: () -> Void
    ) {
        let start = ContinuousClock.now
        guard let child = try? children.start(program, arguments, endsItself: true) else {
            self.init(run: Run(output: "", status: 127, seconds: 0))
            return
        }
        var wasAskedToStop = false
        var stopping: ContinuousClock.Instant?
        while !child.hasEnded {
            if let stopping {
                if ContinuousClock.now - stopping >= settings.time(.checkParktestStops) { break }
            } else if children.areStopped {
                // The signal handler asks it.
                stopping = .now
            } else if ContinuousClock.now - start >= limit {
                child.stop()
                wasAskedToStop = true
                stopping = .now
            }
            pause()
        }
        let seconds = (ContinuousClock.now - start).inSeconds
        let hasEnded = child.hasEnded
        if !hasEnded { children.leaveAlone(child) }
        let output = hasEnded ? child.finalOutput() : (text: child.output, isComplete: false)
        self.init(
            run: Run(
                output: output.text, status: hasEnded ? child.status : -1, seconds: seconds, ended: hasEnded,
                outputIsComplete: output.isComplete),
            wasAskedToStop: wasAskedToStop, isStillRunning: !hasEnded)
    }
}

extension Run {
    /// Runs a program and measures it from outside.
    init(_ program: URL, _ arguments: [String], limit: Duration, children: Children) {
        let start = ContinuousClock.now
        guard let child = try? children.start(program, arguments) else {
            self.init(output: "", status: 127, seconds: 0)
            return
        }
        let ended = child.waitForEnd(limit)
        let seconds = (ContinuousClock.now - start).inSeconds
        if !ended {
            child.stop()
            child.waitForStop()
        }
        let output = child.finalOutput()
        self.init(
            output: output.text, status: child.hasEnded ? child.status : -1, seconds: seconds, ended: ended,
            outputIsComplete: output.isComplete)
    }
}

/// False if the text could not be written, for example to a closed pipe or a full disk.
@discardableResult
func show(_ text: String, on output: FileHandle = .standardOutput) -> Bool {
    do { try output.write(contentsOf: Data("\(text)\n".utf8)) } catch { return false }
    return true
}

/// Straight from CoreGraphics, because the list in AppKit can be late.
func readDisplays() -> [CGRect] { readDisplayIDs().map(CGDisplayBounds) }

private func readDisplays(parking: Bool) -> [CGRect] {
    readDisplayIDs()
        .filter { Screen.isParking(vendor: CGDisplayVendorNumber($0), product: CGDisplayModelNumber($0)) == parking }
        .map(CGDisplayBounds)
}

private func readDisplayIDs() -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
    return Array(ids.prefix(Int(count)))
}

/// Whether a window is open, even if no display shows any of it. macOS keeps listing closed windows, and those
/// that are minimized or in a hidden application, and the public list does not tell them apart. Private and only
/// for reading. Nil if macOS does not say. Not shared with gather-windows, so that a mistake there is noticed here.
func isOrderedIn(_ window: Int) -> Bool? {
    typealias Connection = @convention(c) () -> Int32
    typealias IsOrderedIn = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Bool>) -> CGError
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let connection = dlsym(everywhere, "SLSMainConnectionID"),
        let function = dlsym(everywhere, "SLSWindowIsOrderedIn")
    else { return nil }
    var isOpen = false
    let result = unsafeBitCast(function, to: IsOrderedIn.self)(
        unsafeBitCast(connection, to: Connection.self)(), CGWindowID(window), &isOpen)
    return result == .success ? isOpen : nil
}

/// The number of a window in the window list. Private, because there is no public equivalent. Nil if macOS does
/// not say.
private func accessibilityWindowNumber(_ element: AXUIElement) -> Int? {
    typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let function = dlsym(everywhere, "_AXUIElementGetWindow") else { return nil }
    var number: CGWindowID = 0
    let result = unsafeBitCast(function, to: GetWindow.self)(element, &number)
    return result == .success && number != 0 ? Int(number) : nil
}

/// Needs no permission. Reads no titles.
@MainActor
func readWindows() -> [Window]? {
    let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [NSDictionary] else { return nil }
    var applications: [pid_t: NSRunningApplication?] = [:]
    return list.compactMap { entry in
        // The Dock and the menu bar in view are on higher layers, and the desktop is on a lower one.
        guard let layer = entry[kCGWindowLayer] as? Int, (0..<Int(CGWindowLevelForKey(.dockWindow))).contains(layer),
            let number = entry[kCGWindowNumber] as? Int, let pid = entry[kCGWindowOwnerPID] as? pid_t,
            let bounds = entry[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        let application = applications[pid] ?? NSRunningApplication(processIdentifier: pid)
        applications[pid] = application
        // The others are helpers of macOS, whose windows come and go while someone types.
        guard let application, application.activationPolicy != .prohibited else { return nil }
        return Window(
            number: number, pid: pid, application: application.localizedName ?? "Process \(pid)",
            isTest: application.bundleIdentifier.flatMap(TestAppKind.init(bundleID:)) != nil,
            isOnScreen: entry[kCGWindowIsOnscreen] as? Bool ?? false,
            alpha: entry[kCGWindowAlpha] as? Double ?? 1, frame: frame)
    }.markingMenuBars(on: readDisplays())
}
