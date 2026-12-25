import AppKit
import ApplicationServices
import OmniparkCore
import OmniparkSettings
import Synchronization

/// The Mac that this command runs on. Displays and applications are read once, at the start.
public final class RunningMac: Mac {
    /// Accessibility elements can be used from any thread.
    private struct Element: @unchecked Sendable {
        let reference: AXUIElement
    }

    public let isTrusted = AXIsProcessTrusted()
    public let terminalName: String?
    public let terminalPid: Int32?
    public let displays: [Display]
    public let applications: [Application]
    /// For an application to answer one request.
    private let request: Duration
    /// Nil if macOS did not say.
    private let arrangement: [CGDirectDisplayID: CGRect]?
    private let elements = Mutex<[Element]>([])
    /// A window that has no number is known too.
    private struct Numbered { let number: Int? }
    private let numbers = Mutex<[Int: Numbered]>([:])
    /// How often a window did not say its number.
    private let refusals = Mutex<[Int: Int]>([:])

    @MainActor
    public init(request: Duration) {
        self.request = request
        // Without a running NSApplication, AppKit leaves out the menu bars of all displays but the main one.
        NSApplication.shared.setActivationPolicy(.prohibited)
        let terminal = Self.findTerminal()
        terminalName = terminal?.localizedName
        terminalPid = terminal?.processIdentifier
        arrangement = Self.readArrangement()
        displays = Self.readDisplays()
        applications = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy != .prohibited && $0.processIdentifier != getpid() }
            .map {
                Application(
                    pid: $0.processIdentifier, name: $0.localizedName ?? "Process \($0.processIdentifier)",
                    bundleID: $0.bundleIdentifier, isHidden: $0.isHidden,
                    isBackground: $0.activationPolicy == .accessory)
            }
    }

    public func isRunning(_ application: Application) -> Bool {
        kill(application.pid, 0) == 0 || errno == EPERM
    }

    // MARK: Reading windows

    public func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        var windows: [AppWindow] = []
        for reference in try references(of: application) {
            if let window = try window(reference, of: application) { windows.append(window) }
        }
        return windows
    }

    /// Asks only the application for the list, and none of the windows in it.
    private func references(of application: Application) throws(NoAnswer) -> [AXUIElement] {
        let element = AXUIElementCreateApplication(application.pid)
        limitWaiting(for: element)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) {
        case .success: return value as? [AXUIElement] ?? []
        case .noValue, .attributeUnsupported: return []
        default: throw NoAnswer()
        }
    }

    /// Reads one window by its number, and no other one. Nil if the application does not list it.
    func window(numbered number: Int, of application: Application) throws(NoAnswer) -> AppWindow? {
        var isAnyUnknown = false
        for reference in try references(of: application) {
            let id = knownID(of: reference)
            do {
                guard try knownNumber(of: id) == number else { continue }
            } catch {
                isAnyUnknown = true
                continue
            }
            return try look(at: id, inHiddenApplication: application.isHidden)
        }
        // It could be the one that did not answer.
        if isAnyUnknown { throw NoAnswer() }
        return nil
    }

    /// The same window keeps its ID.
    private func knownID(of reference: AXUIElement) -> Int {
        let id = elements.withLock { elements in elements.firstIndex { CFEqual($0.reference, reference) } }
        if let id { return id }
        limitWaiting(for: reference)
        let element = Element(reference: reference)
        return elements.withLock {
            $0.append(element)
            return $0.count - 1
        }
    }

    /// Asked until it is known, but only twice of a window that does not answer, because it holds up the others.
    private func knownNumber(of id: Int) throws(NoAnswer) -> Int? {
        let known = numbers.withLock { $0[id] }
        if let known { return known.number }
        guard refusals.withLock({ $0[id, default: 0] }) < 2 else { throw NoAnswer() }
        do {
            let number = try windowNumber(of: element(id))
            numbers.withLock { $0[id] = Numbered(number: number) }
            return number
        } catch {
            refusals.withLock { $0[id, default: 0] += 1 }
            throw error
        }
    }

    /// Whether it answers a simple question about itself.
    func answers(_ pid: Int32) -> Bool {
        let element = AXUIElementCreateApplication(pid)
        limitWaiting(for: element)
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) != .cannotComplete
    }

    /// Nil if the window has closed, or is not a window at all.
    private func window(_ reference: AXUIElement, of application: Application) throws(NoAnswer) -> AppWindow? {
        limitWaiting(for: reference)
        guard let (kind, frame) = try look(at: reference, inHiddenApplication: application.isHidden) else { return nil }
        let element = Element(reference: reference)
        let id = elements.withLock {
            $0.append(element)
            return $0.count - 1
        }
        return AppWindow(id: id, kind: kind, frame: frame)
    }

    /// Asks once. Nil if the window has closed, or is not a window at all.
    private func look(
        at reference: AXUIElement, inHiddenApplication: Bool
    ) throws(NoAnswer) -> (kind: AppWindow.Kind, frame: CGRect)? {
        guard let values = try read(
            [kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen", kAXPositionAttribute, kAXSizeAttribute],
            of: reference)
        else { return nil }
        let subrole = values[0] as? String
        guard let frame = frame(position: values[3], size: values[4]) else {
            if subrole == kAXStandardWindowSubrole { throw NoAnswer() }
            return nil
        }
        let kind = AppWindow.Kind(
            subrole: subrole, isMinimized: values[1] as? Bool == true, isFullscreen: values[2] as? Bool == true,
            inHiddenApplication: inHiddenApplication)
        return (kind, frame)
    }

    public func listedWindows() -> [ListedWindow]? { list(.optionOnScreenOnly)?.map(\.window) }

    public func offScreenWindows() -> [OffScreenWindow]? {
        guard let open = OpenWindows(), let all = list(.optionAll) else { return nil }
        // Menu bars and the like are on other layers.
        return all.filter { !$0.isOnScreen && $0.window.layer == 0 }.map {
            OffScreenWindow(window: $0.window, isOpenHere: open.isOpenHere($0.window))
        }
    }

    private func list(_ option: CGWindowListOption) -> [(window: ListedWindow, isOnScreen: Bool)]? {
        guard let list = CGWindowListCopyWindowInfo([option, .excludeDesktopElements], kCGNullWindowID)
            as? [NSDictionary]
        else { return nil }
        return list.compactMap { entry in
            guard let number = entry[kCGWindowNumber] as? Int, let pid = entry[kCGWindowOwnerPID] as? Int32,
                let layer = entry[kCGWindowLayer] as? Int, let bounds = entry[kCGWindowBounds] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            let window = ListedWindow(
                number: number, pid: pid, layer: layer, alpha: entry[kCGWindowAlpha] as? Double ?? 1, frame: frame)
            return (window, entry[kCGWindowIsOnscreen] as? Bool ?? false)
        }
    }

    // MARK: Moving windows

    /// Not from NSRunningApplication, which can be late.
    public func isHidden(_ application: Application) throws(NoAnswer) -> Bool {
        let element = AXUIElementCreateApplication(application.pid)
        limitWaiting(for: element)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXHiddenAttribute as CFString, &value)
        if result == .cannotComplete { throw NoAnswer() }
        return value as? Bool == true
    }

    public func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? {
        guard let (kind, frame) = try look(at: element(window), inHiddenApplication: inHiddenApplication)
        else { return nil }
        return AppWindow(id: window, kind: kind, frame: frame)
    }

    public func frame(of window: Int) throws(NoAnswer) -> CGRect? {
        guard let values = try read([kAXPositionAttribute, kAXSizeAttribute], of: element(window)) else { return nil }
        guard let frame = frame(position: values[0], size: values[1]) else { throw NoAnswer() }
        return frame
    }

    public func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        var position = position
        try set(kAXPositionAttribute, AXValueCreate(.cgPoint, &position), of: window)
    }

    public func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        var size = size
        try set(kAXSizeAttribute, AXValueCreate(.cgSize, &size), of: window)
    }

    private func set(_ attribute: String, _ value: AXValue?, of window: Int) throws(NoAnswer) {
        guard let value else { return }
        let result = AXUIElementSetAttributeValue(element(window), attribute as CFString, value)
        if result == .cannotComplete { throw NoAnswer() }
    }

    public func number(of window: Int) -> Int? { try? windowNumber(of: element(window)) }

    // MARK: Accessibility

    private func element(_ window: Int) -> AXUIElement { elements.withLock { $0[window] }.reference }

    private func limitWaiting(for element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, Float(request.inSeconds))
    }

    /// Reads several attributes with one request. Nil if the window has closed.
    private func read(_ attributes: [String], of element: AXUIElement) throws(NoAnswer) -> [AnyObject]? {
        var values: CFArray?
        switch AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &values) {
        case .success: break
        case .invalidUIElement: return nil
        default: throw NoAnswer()
        }
        guard let values = values as? [AnyObject], values.count == attributes.count else { throw NoAnswer() }
        let errors = values.compactMap(error)
        if errors.contains(.invalidUIElement) { return nil }
        if errors.contains(.cannotComplete) { throw NoAnswer() }
        return values
    }

    /// An attribute that could not be read has an error in place of its value.
    private func error(_ value: AnyObject) -> AXError? {
        var error = AXError.success
        guard let value = accessibilityValue(value), AXValueGetValue(value, .axError, &error) else { return nil }
        return error
    }

    private func frame(position: AnyObject, size: AnyObject) -> CGRect? {
        var frame = CGRect.zero
        guard let position = accessibilityValue(position), let size = accessibilityValue(size),
            AXValueGetValue(position, .cgPoint, &frame.origin), AXValueGetValue(size, .cgSize, &frame.size)
        else { return nil }
        return frame
    }

    private func accessibilityValue(_ value: AnyObject) -> AXValue? {
        CFGetTypeID(value) == AXValueGetTypeID() ? (value as! AXValue) : nil
    }

    // MARK: Displays and the terminal

    /// The main thread must run its run loop meanwhile, because macOS reports changes there.
    public func displaysHaveChanged() -> Bool { arrangement == nil || Self.readArrangement() != arrangement }

    /// Straight from CoreGraphics, because the list in AppKit can be late. The main display is at 0, 0.
    private static func readArrangement() -> [CGDirectDisplayID: CGRect]? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return Dictionary(ids.prefix(Int(count)).map { ($0, CGDisplayBounds($0)) }, uniquingKeysWith: { first, _ in first })
    }

    @MainActor
    private static func readDisplays() -> [Display] {
        let main = CGMainDisplayID()
        let mainHeight = CGDisplayBounds(main).height
        return NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            else { return nil }
            return Display(
                vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id), isMain: id == main,
                frame: CGDisplayBounds(id), usable: screen.visibleFrame.fromAppKit(mainDisplayHeight: mainHeight))
        }
    }

    /// The nearest application with a Dock icon among the programs that started this one.
    private static func findTerminal() -> NSRunningApplication? {
        var pid = getppid()
        while pid > 1 {
            if let application = NSRunningApplication(processIdentifier: pid), application.activationPolicy == .regular {
                return application
            }
            var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            var process = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            guard sysctl(&query, UInt32(query.count), &process, &size, nil, 0) == 0, size > 0 else { return nil }
            pid = process.kp_eproc.e_ppid
        }
        return nil
    }
}
