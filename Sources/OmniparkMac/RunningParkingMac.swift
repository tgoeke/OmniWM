import AppKit
import CVirtualDisplay
import Foundation
import OmniparkCore
import OmniparkSettings
import TestAppCore

/// The Mac that `parktest` runs on.
@MainActor
public final class RunningParkingMac: NSObject, ParkingMac, NSApplicationDelegate {
    private let mac: RunningMac
    private let stop: StopRequest
    private let settings: Settings
    private var parkingDisplay: CVirtualDisplay?
    private var wasCreated = false
    private var ownWindows: [Int: OwnWindow] = [:]
    /// From the number of a window to what `RunningMac` calls it.
    private var others: [Int: Int] = [:]
    private var testProcess: TestAppProcess?
    private let saved = SavedFolder.standard
    public private(set) var sleeps = 0
    public private(set) var isAsleep = false

    public init(stop: StopRequest, settings: Settings) {
        mac = RunningMac(request: settings.time(.rescueRequest))
        self.stop = stop
        self.settings = settings
        super.init()
        NSApp.delegate = self
        // Lets AppKit follow the displays, for their names and usable areas.
        NSApp.finishLaunching()
        DisplayReader.startListening()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    public var isScreenAsleep: Bool { CGDisplayIsAsleep(CGMainDisplayID()) != 0 }

    @objc private func willSleep() {
        sleeps += 1
        isAsleep = true
    }

    @objc private func didWake() { isAsleep = false }

    /// Someone chose Quit, or is logging out. The windows must return first.
    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        stop.make()
        return .terminateCancel
    }

    // MARK: Before a test

    public func lock() -> LockResult { FileLock.parktestPath.map { FileLock(path: $0).result } ?? .failed }
    public var applications: [Application] { mac.applications }
    public var isTrusted: Bool { mac.isTrusted }
    public var terminalName: String? { mac.terminalName }
    public var canNumberWindows: Bool { canNumberAccessibilityWindows }
    public var missingDisplayParts: [String] { CVirtualDisplayMissingParts() }

    /// The one that was built or installed beside this program.
    public let gatherWindows: String? = {
        guard let folder = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
        else { return nil }
        let path = folder.appending(path: "gather-windows").path
        var file = stat()
        guard stat(path, &file) == 0, file.st_mode & S_IFMT == S_IFREG, access(path, X_OK) == 0 else { return nil }
        return path
    }()

    // MARK: Saved positions

    public func save(_ data: Data) -> Bool { saved.save(data) }
    public func readSaved() throws(Unreadable) -> Data? { try saved.read() }
    public func deleteSaved() -> Bool { saved.delete() }
    public func setSavedAside() -> String? { saved.setAside() }
    public var savedPath: String { saved.file }
    public var date: Date { Date() }
    public var macStart: String? { Starts.mac }
    public var pid: Int32 { getpid() }
    public func processStart(of pid: Int32) throws(NoAnswer) -> Int? { try Starts.process(pid) }

    // MARK: Time

    public var now: Duration { DisplayReader.now }
    public var awake: Duration { DisplayReader.awake }
    public var stopWasRequested: Bool { stop.wasMade }

    /// Handles events meanwhile, because AppKit and the display changes depend on them.
    public func wait(_ duration: Duration) {
        // Not a Date, because the clock can be changed meanwhile.
        let end = awake + duration
        while awake < end {
            autoreleasepool {
                let rest = Date(timeIntervalSinceNow: (end - awake).inSeconds)
                if let event = NSApp.nextEvent(matching: .any, until: rest, inMode: .default, dequeue: true) {
                    NSApp.sendEvent(event)
                }
            }
        }
    }

    public func say(_ text: String) { OmniparkMac.say(text, to: STDOUT_FILENO) }

    // MARK: Displays

    public func readings() -> [DisplayReading] { DisplayReader.readings() }
    public func usableArea(of display: UInt32) -> CGRect? { DisplayReader.usableArea(of: display) }

    public func createParkingDisplay() -> UInt32? {
        guard !wasCreated else { return nil }
        wasCreated = true
        parkingDisplay = CVirtualDisplay(
            name: ParkingDisplay.name, vendor: ParkingDisplay.vendor, product: ParkingDisplay.product,
            serial: ParkingDisplay.serial, width: UInt32(ParkingDisplay.size.width),
            height: UInt32(ParkingDisplay.size.height), refreshRate: 60)
        return parkingDisplay?.displayID
    }

    public func setOrigins(_ origins: [UInt32: CGPoint]) -> Bool {
        var change: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&change) == .success else { return false }
        for (display, origin) in origins {
            guard CGConfigureDisplayOrigin(change, display, Int32(origin.x), Int32(origin.y)) == .success else {
                CGCancelDisplayConfiguration(change)
                return false
            }
        }
        // Never saved as the owner's settings.
        return CGCompleteDisplayConfiguration(change, .forAppOnly) == .success
    }

    public func removeParkingDisplay() {
        parkingDisplay?.remove()
        parkingDisplay = nil
    }

    // MARK: Windows

    public func openOwnWindows(at frames: [CGRect]) -> [Int] {
        NSApp.setActivationPolicy(.accessory)
        return frames.map { frame in
            let window = OwnWindow()
            window.setFrame(appKitFrame(frame), display: false)
            window.orderFrontRegardless()
            ownWindows[window.windowNumber] = window
            return window.windowNumber
        }
    }

    public func closeOwnWindows() {
        for window in ownWindows.values { window.close() }
        ownWindows = [:]
    }

    public func windows(of application: Application) throws(NoAnswer) -> [AppWindow] {
        try mac.windows(of: application).compactMap { window in
            guard let number = mac.number(of: window.id) else { return nil }
            others[number] = window.id
            return AppWindow(id: number, kind: window.kind, frame: window.frame)
        }
    }

    public func listedWindows() -> [ListedWindow]? { mac.listedWindows() }

    /// Straight from the window list. Only this window is looked up, and its title is not read.
    public func frame(of window: Int) -> CGRect? {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window)) as? [NSDictionary]
        guard let bounds = list?.first?[kCGWindowBounds] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }

    public func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        if let own = ownWindows[window] {
            let size = own.frame.size
            own.setFrame(appKitFrame(CGRect(origin: position, size: size)), display: true)
        } else if let other = others[window] {
            try mac.setPosition(position, of: other)
        }
    }

    public func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {
        if let own = ownWindows[window] {
            let origin = appKitFrame(own.frame).origin
            own.setFrame(appKitFrame(CGRect(origin: origin, size: size)), display: true)
        } else if let other = others[window] {
            try mac.setSize(size, of: other)
        }
    }

    // MARK: Test applications

    public func hasTestApp(_ kind: TestAppKind) -> Bool { TestAppProcess.program(kind) != nil }

    public func startTestApp(_ kind: TestAppKind, _ arguments: [String]) -> Bool {
        guard testProcess?.status.end != nil || testProcess == nil, let program = TestAppProcess.program(kind)
        else { return false }
        guard let started = try? TestAppProcess(program, arguments, settings: settings) else { return false }
        testProcess = started
        return true
    }

    public var testApp: TestAppStatus? { testProcess?.status }
    public func quitTestApp() { testProcess?.quit() }
    public func killTestApp() { testProcess?.kill() }

    public func forgetSavedPosition() -> Bool {
        let domain = TestAppKind.reopener.bundleID
        // The application saved it from another process.
        CFPreferencesAppSynchronize(domain as CFString)
        UserDefaults.standard.removePersistentDomain(forName: domain)
        CFPreferencesAppSynchronize(domain as CFString)
        return UserDefaults.standard.persistentDomain(forName: domain)?.isEmpty ?? true
    }

    /// Works the same in both directions.
    private func appKitFrame(_ frame: CGRect) -> CGRect {
        frame.fromAppKit(mainDisplayHeight: CGDisplayBounds(CGMainDisplayID()).height)
    }
}

/// Never fails, even if nobody reads the output or the terminal window is closed.
public func say(_ text: String, to descriptor: Int32) {
    let bytes = Array((text + "\n").utf8)
    _ = write(descriptor, bytes, bytes.count)
}
