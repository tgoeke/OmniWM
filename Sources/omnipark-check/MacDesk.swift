import AppKit
import ApplicationServices
import CheckCore
import OmniparkSettings
import TestAppCore

/// The Mac that this command runs on.
@MainActor
final class MacDesk: Desk {
    private let gatherWindows: URL
    private let applications: URL
    private let children: Children
    private let settings: Settings
    private var open: [Int: Child] = [:]

    /// Nil if the programs that it needs were not built.
    init?(children: Children, settings: Settings) {
        guard let folder = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
        else { return nil }
        gatherWindows = folder.appending(path: "gather-windows")
        applications = Self.testApplications(near: folder)
        self.children = children
        self.settings = settings
        let programs = [gatherWindows, Self.program(.windows, in: applications), Self.program(.frozen, in: applications)]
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

    /// An application that does not answer counts as one with a lost window, so that nothing is opened.
    func isHiddenOnPurpose(_ window: Window) -> Bool {
        guard let application = NSRunningApplication(processIdentifier: window.pid),
            application.activationPolicy == .regular, !application.isHidden
        else { return true }
        let reported = value(kAXWindowsAttribute, of: AXUIElementCreateApplication(window.pid)) as? [AXUIElement]
        return reported?.contains {
            value(kAXMinimizedAttribute, of: $0) as? Bool == true && frame(of: $0)?.isClose(to: window.frame) == true
        } ?? false
    }

    private func value(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementSetMessagingTimeout(element, Float(settings.time(.rescueRequest).inSeconds))
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        var frame = CGRect.zero
        guard let position = value(kAXPositionAttribute, of: window), CFGetTypeID(position) == AXValueGetTypeID(),
            let size = value(kAXSizeAttribute, of: window), CFGetTypeID(size) == AXValueGetTypeID(),
            AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
            AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
        else { return nil }
        return frame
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
func readDisplays() -> [CGRect] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
    return ids.prefix(Int(count)).map(CGDisplayBounds)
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
    }.withoutMenuBars(on: readDisplays())
}
