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
    public let displays: [Display]
    public let applications: [Application]
    /// For an application to answer one request.
    private let request: Duration
    private let elements = Mutex<[Element]>([])

    @MainActor
    public init(request: Duration) {
        self.request = request
        // Without a running NSApplication, AppKit leaves out the menu bars of all displays but the main one.
        NSApplication.shared.setActivationPolicy(.prohibited)
        terminalName = Self.findTerminalName()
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
        let element = AXUIElementCreateApplication(application.pid)
        limitWaiting(for: element)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) {
        case .success: break
        case .noValue, .attributeUnsupported: return []
        default: throw NoAnswer()
        }
        var windows: [AppWindow] = []
        for reference in value as? [AXUIElement] ?? [] {
            if let window = try window(reference, of: application) { windows.append(window) }
        }
        return windows
    }

    /// Nil if the window has closed, or is not a window at all.
    private func window(_ reference: AXUIElement, of application: Application) throws(NoAnswer) -> AppWindow? {
        limitWaiting(for: reference)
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
            inHiddenApplication: application.isHidden)
        let element = Element(reference: reference)
        let id = elements.withLock {
            $0.append(element)
            return $0.count - 1
        }
        return AppWindow(id: id, kind: kind, frame: frame)
    }

    public func listedWindows() -> [ListedWindow]? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [NSDictionary] else { return nil }
        return list.compactMap { entry in
            guard let number = entry[kCGWindowNumber] as? Int, let pid = entry[kCGWindowOwnerPID] as? Int32,
                let layer = entry[kCGWindowLayer] as? Int, let bounds = entry[kCGWindowBounds] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return ListedWindow(
                number: number, pid: pid, layer: layer, alpha: entry[kCGWindowAlpha] as? Double ?? 1, frame: frame)
        }
    }

    // MARK: Moving windows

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

    /// The number of a window in the CoreGraphics list. Nil if macOS does not say.
    func number(of window: Int) -> Int? { windowNumber(of: element(window)) }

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
    private static func findTerminalName() -> String? {
        var pid = getppid()
        while pid > 1 {
            if let application = NSRunningApplication(processIdentifier: pid), application.activationPolicy == .regular {
                return application.localizedName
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
