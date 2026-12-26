import AppKit
import ApplicationServices
import OmniSpaceParkCore
import OmniSpaceParkSettings
import Synchronization

extension NoAnswer {
    /// `AXIsProcessTrusted` is true if the terminal may control only some applications. Every request to another one
    /// then fails with this error.
    init(_ error: AXError) { self.init(isForbidden: error == .apiDisabled) }
}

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
    private let numbers = Mutex(WindowNumbers())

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
        case let error: throw NoAnswer(error)
        }
    }

    /// Reads one window by its number, and no other one. Nil if the application does not list it.
    func window(numbered number: Int, of application: Application) throws(NoAnswer) -> AppWindow? {
        let ids = try references(of: application).map(knownID)
        let start = ContinuousClock.now
        let id = try numbers.withLock { (numbers) throws(NoAnswer) in
            try numbers.find(
                number, among: ids, ask: { (id) throws(NoAnswer) in try windowNumber(of: element(id)) },
                now: { start.duration(to: .now) }, slow: request, answers: { answers(application.pid) })
        }
        return try id.flatMap { (id) throws(NoAnswer) in try look(at: id, inHiddenApplication: application.isHidden) }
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
        let values = try read(
            [kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen", kAXPositionAttribute, kAXSizeAttribute],
            of: reference)
        return try Self.window(values, inHiddenApplication: inHiddenApplication)
    }

    /// From the answer to `look`.
    static func window(
        _ values: [AnyObject]?, inHiddenApplication: Bool
    ) throws(NoAnswer) -> (kind: AppWindow.Kind, frame: CGRect)? {
        guard let values else { return nil }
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
        try Self.confirmAnswer(result)
        return value as? Bool == true
    }

    public func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? {
        guard let (kind, frame) = try look(at: element(window), inHiddenApplication: inHiddenApplication)
        else { return nil }
        return AppWindow(id: window, kind: kind, frame: frame)
    }

    public func frame(of window: Int) throws(NoAnswer) -> CGRect? {
        guard let values = try read([kAXPositionAttribute, kAXSizeAttribute], of: element(window)) else { return nil }
        guard let frame = Self.frame(position: values[0], size: values[1]) else { throw NoAnswer() }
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
        try Self.confirmAnswer(AXUIElementSetAttributeValue(element(window), attribute as CFString, value))
    }

    /// Any other error is an answer too, and what the window did shows in its frame.
    static func confirmAnswer(_ result: AXError) throws(NoAnswer) {
        if result == .cannotComplete || result == .apiDisabled { throw NoAnswer(result) }
    }

    public func number(of window: Int) throws(NoAnswer) -> Int? {
        try Self.numberUnlessForbidden { () throws(NoAnswer) in try windowNumber(of: element(window)) }
    }

    /// Without a number, positions are compared. But a refusal means that nothing about the window is certain.
    static func numberUnlessForbidden(_ read: () throws(NoAnswer) -> Int?) throws(NoAnswer) -> Int? {
        do throws(NoAnswer) { return try read() } catch {
            if error.isForbidden { throw error }
            return nil
        }
    }

    // MARK: Accessibility

    private func element(_ window: Int) -> AXUIElement { elements.withLock { $0[window] }.reference }

    private func limitWaiting(for element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, Float(request.inSeconds))
    }

    /// Reads several attributes with one request. Nil if the window has closed.
    private func read(_ attributes: [String], of element: AXUIElement) throws(NoAnswer) -> [AnyObject]? {
        var values: CFArray?
        let result = AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &values)
        return try Self.values(values as? [AnyObject], result, count: attributes.count)
    }

    /// The request can succeed with an error in place of each value.
    static func values(_ values: [AnyObject]?, _ result: AXError, count: Int) throws(NoAnswer) -> [AnyObject]? {
        switch result {
        case .success: break
        case .invalidUIElement: return nil
        case let error: throw NoAnswer(error)
        }
        guard let values, values.count == count else { throw NoAnswer() }
        let errors = values.compactMap(error)
        if errors.contains(.apiDisabled) { throw NoAnswer(.apiDisabled) }
        if errors.contains(.invalidUIElement) { return nil }
        if errors.contains(.cannotComplete) { throw NoAnswer() }
        return values
    }

    /// An attribute that could not be read has an error in place of its value.
    private static func error(_ value: AnyObject) -> AXError? {
        var error = AXError.success
        guard let value = accessibilityValue(value), AXValueGetValue(value, .axError, &error) else { return nil }
        return error
    }

    private static func frame(position: AnyObject, size: AnyObject) -> CGRect? {
        var frame = CGRect.zero
        guard let position = accessibilityValue(position), let size = accessibilityValue(size),
            AXValueGetValue(position, .cgPoint, &frame.origin), AXValueGetValue(size, .cgSize, &frame.size)
        else { return nil }
        return frame
    }

    private static func accessibilityValue(_ value: AnyObject) -> AXValue? {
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
