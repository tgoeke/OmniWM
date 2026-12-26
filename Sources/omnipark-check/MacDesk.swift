import AppKit
import ApplicationServices
import CheckCore
import ColorSync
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
        var arguments = ["--frame", frameOption(frame)]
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
    var displayStates: [DisplayState] { readDisplayStates() }
    var parkingDisplay: CGRect? { readDisplays(parking: true).first }

    /// The same path as in `parktest`. A test compares the two.
    nonisolated static let savedPositions = URL.applicationSupportDirectory.path + "/omnipark/parktest-positions.json"

    var parktestHasSavedPositions: Bool? { isSaved(at: Self.savedPositions) }

    var restoreCommand: String { omnipark_check.restoreCommand(of: parktest) }

    var parktestPids: Set<Int32>? { processes(named: "parktest") }

    var terminalPid: Int32? {
        var pid = getppid()
        while pid > 1 {
            if NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular { return pid }
            guard let parent = parent(of: pid) else { return nil }
            pid = parent
        }
        return nil
    }

    /// The same folder as in `parktest`. A test compares the two.
    nonisolated static let logFolder = URL.libraryDirectory.path + "/Logs/omnipark"

    var printableNames: Set<String> {
        let applications = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }
            .map { $0.localizedName ?? "Process \($0.processIdentifier)" }
        let displays = NSScreen.screens.map(\.localizedName) + readDisplayIDs(evenMirrored: true).map { "Display \($0)" }
        return Set(applications + displays + [gatherWindows.path, Self.savedPositions, Self.logFolder])
    }

    func ordinaryWindows(of pid: Int32) -> [Int: CGRect]? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [NSDictionary] else { return nil }
        let numbers = Set(list.filter { $0[kCGWindowOwnerPID] as? pid_t == pid && $0[kCGWindowLayer] as? Int == 0 }
            .compactMap { $0[kCGWindowNumber] as? Int })
        // parktest does not ask it either then.
        guard !numbers.isEmpty else { return [:] }

        // As patient as parktest.
        let request = Float(settings.time(.parkingRequest).inSeconds)
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, request)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) {
        case .success: break
        case .noValue, .attributeUnsupported: return [:]
        default: return nil
        }
        var places: [Int: CGRect] = [:]
        for window in value as? [AXUIElement] ?? [] {
            AXUIElementSetMessagingTimeout(window, request)
            var values: CFArray?
            let names = [kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen", kAXPositionAttribute, kAXSizeAttribute]
            switch AXUIElementCopyMultipleAttributeValues(window, names as CFArray, [], &values) {
            case .success: break
            case .cannotComplete: return nil
            default: continue
            }
            guard let values = values as? [AnyObject], values.count == names.count,
                values[0] as? String == kAXStandardWindowSubrole, values[1] as? Bool != true, values[2] as? Bool != true,
                let frame = accessibilityFrame(values[3], values[4]), let number = accessibilityWindowNumber(window),
                numbers.contains(number)
            else { continue }
            places[number] = frame
        }
        return places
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
            try? children.start(
                program, ["--count", "\(count)", "--frame", frameOption(frame), "--title", title])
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

    func parktest(_ arguments: [String], limit: Duration, look: () -> Void, stillRuns: () -> Void) -> ParktestRun {
        ParktestRun(
            parktest, arguments, limit: limit, settings: settings, children: children, stillRuns: stillRuns
        ) {
            look()
            wait(settings.time(.checkPauseBetweenWindowLists))
        }
    }
}

/// In whole points. The test application refuses a number that is not one.
func frameOption(_ frame: CGRect) -> String {
    [frame.minX, frame.minY, frame.width, frame.height].map { number in
        Int(exactly: number.rounded()).map(String.init) ?? "\(number)"
    }.joined(separator: ",")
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
    /// Never ends it by force, and never ends before it: after `limit`, or after Ctrl-C, it gets all the time that
    /// it needs to return the windows. `pause` is called again and again meanwhile. `stillRuns` is called for every
    /// further Ctrl-C, and each time that `check.parktestStops` has passed.
    @MainActor
    init(
        _ program: URL, _ arguments: [String], limit: Duration, settings: Settings, children: Children,
        stillRuns: () -> Void, pause: () -> Void
    ) {
        let start = ContinuousClock.now
        guard let child = try? children.start(program, arguments, endsItself: true) else {
            self.init(run: Run(output: "", status: 127, seconds: 0))
            return
        }
        var wasAskedToStop = false
        var stoppedLate = false
        /// Since it was asked to stop, or since the last `stillRuns` after that.
        var waiting: ContinuousClock.Instant?
        var signals = 0
        while !child.hasEnded {
            if let since = waiting {
                let isLate = ContinuousClock.now - since >= settings.time(.checkParktestStops)
                if isLate || children.signalCount > signals {
                    signals = children.signalCount
                    stillRuns()
                }
                if isLate { (stoppedLate, waiting) = (true, .now) }
            } else if children.areStopped {
                // The signal handler asks it.
                (signals, waiting) = (children.signalCount, .now)
            } else if ContinuousClock.now - start >= limit {
                child.stop()
                wasAskedToStop = true
                (signals, waiting) = (children.signalCount, .now)
            }
            pause()
        }
        let seconds = (ContinuousClock.now - start).inSeconds
        let output = child.finalOutput()
        self.init(
            run: Run(
                output: output.text, status: child.status, seconds: seconds, outputIsComplete: output.isComplete),
            wasAskedToStop: wasAskedToStop, stoppedLate: stoppedLate)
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

private func readDisplayIDs(evenMirrored: Bool = false) -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    let read = evenMirrored ? CGGetOnlineDisplayList : CGGetActiveDisplayList
    guard read(UInt32(ids.count), &ids, &count) == .success else { return [] }
    return Array(ids.prefix(Int(count)))
}

/// Of the physical displays.
func readDisplayStates() -> [DisplayState] {
    readDisplayIDs(evenMirrored: true)
        .filter { !Screen.isParking(vendor: CGDisplayVendorNumber($0), product: CGDisplayModelNumber($0)) }
        .map { id in
            let uuid = CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            return DisplayState(
                identity: uuid ?? "display \(id)", frame: CGDisplayBounds(id),
                mode: CGDisplayCopyDisplayMode(id).map {
                    DisplayState.Mode(
                        pixels: CGSize(width: $0.pixelWidth, height: $0.pixelHeight), refreshRate: $0.refreshRate)
                },
                isMirror: CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay)
        }
}

/// Nil if macOS does not say.
func parent(of pid: pid_t) -> pid_t? {
    var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    var process = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    guard sysctl(&query, UInt32(query.count), &process, &size, nil, 0) == 0, size > 0 else { return nil }
    return process.kp_eproc.e_ppid
}

/// Every process with this name, also one that this command did not start. Nil if macOS gives no list.
func processes(named name: String) -> Set<pid_t>? {
    // Room for some that start between the two calls.
    let spareSize = 100
    var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + spareSize)
    let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
    guard count > 0 else { return nil }
    return Set(pids.prefix(Int(count)).filter { pid in
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) == name
    })
}

private func accessibilityFrame(_ position: AnyObject, _ size: AnyObject) -> CGRect? {
    var frame = CGRect.zero
    guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
        AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin), AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
    else { return nil }
    return frame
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

/// Nil if macOS does not say, or if the folder is a link, which `parktest` does not follow.
func isSaved(at path: String) -> Bool? {
    var about = stat()
    let folder = (path as NSString).deletingLastPathComponent
    guard lstat(folder, &about) == 0 else { return errno == ENOENT ? false : nil }
    guard about.st_mode & S_IFMT == S_IFDIR else { return nil }
    if lstat(path, &about) == 0 { return true }
    return errno == ENOENT ? false : nil
}

/// In quotes if a shell would take the path for something else.
func restoreCommand(of parktest: URL) -> String {
    let path = parktest.path
    let isPlain = path.wholeMatch(of: /[A-Za-z0-9\/._-]+/) != nil
    return (isPlain ? path : "'\(path.replacing("'", with: "'\\''"))'") + " restore"
}
