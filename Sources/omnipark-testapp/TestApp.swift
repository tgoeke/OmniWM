import AppKit
import OmniparkSettings
import TestAppCore

@MainActor
final class TestApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let kind: TestAppKind
    private let options: Options
    private let settings: Settings
    /// More than one only with `--count`. Only a single window can have another state, fight or remember its place.
    private let windows: [TestWindow]
    private var window: TestWindow { windows[0] }
    private var isFullscreen = false
    private var fight: FightRules?

    init(kind: TestAppKind, options: Options, settings: Settings) {
        self.kind = kind
        self.options = options
        self.settings = settings
        windows = options.frames.map { _ in
            TestWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        addQuitMenu()
        for (window, frame) in zip(windows, options.frames) {
            prepare(window, at: frame)
            window.orderFrontRegardless()
        }
        // Info.plist starts the application in the background, so that opening it takes no focus.
        NSApp.setActivationPolicy(.regular)
        Task { await start() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        guard kind == .reopener else { return }
        window.saveFrame(usingName: TestAppKind.savedFrameName)
        UserDefaults.standard.synchronize()
    }

    func windowDidEnterFullScreen(_ notification: Notification) { isFullscreen = true }
    func windowDidExitFullScreen(_ notification: Notification) { isFullscreen = false }
    func windowDidMove(_ notification: Notification) { fightBack() }
    func windowDidResize(_ notification: Notification) { fightBack() }
    func windowDidDeminiaturize(_ notification: Notification) { fightBack() }

    private func prepare(_ window: TestWindow, at frame: CGRect) {
        window.delegate = self
        window.title = options.title ?? "\(kind.name): safe to close"
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.animationBehavior = .none
        window.collectionBehavior = options.state == .fullscreen ? .fullScreenPrimary : .fullScreenNone
        window.mayTakeFocus = options.state == .fullscreen
        // Test Reopener shows what macOS does with a remembered position, so it does not resist.
        window.staysWherePut = kind != .reopener && options.state != .fullscreen

        if let content = window.contentView {
            let label = NSTextField(
                wrappingLabelWithString: "\(kind.name)\nThis is a test window. It is safe to close.")
            label.alignment = .center
            label.frame = content.bounds.insetBy(dx: 8, dy: 8)
            label.autoresizingMask = [.width, .height]
            content.addSubview(label)
        }

        window.setFrame(appKitFrame(frame), display: false)
        if kind == .reopener {
            let found = window.setFrameUsingName(TestAppKind.savedFrameName)
            say(found ? "asked for the remembered position" : "no position is remembered")
            window.setFrameAutosaveName(TestAppKind.savedFrameName)
        }
    }

    private func start() async {
        await settle()
        switch options.state {
        case .normal: break
        case .minimized: window.miniaturize(nil)
        case .hidden: NSApp.hide(nil)
        case .fullscreen:
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.toggleFullScreen(nil)
        }
        let end = ContinuousClock.now + settings.time(.testAppsStateChanges)
        while state != options.state, ContinuousClock.now < end {
            try? await Task.sleep(for: settings.time(.testAppsPauseBetweenLooks))
        }

        for window in windows {
            let frame = realFrame(of: window)
            let numbers = [frame.minX, frame.minY, frame.width, frame.height].map { "\(Int($0.rounded()))" }
            say("opened pid=\(getpid()) window=\(window.windowNumber) "
                + "frame=\(numbers.joined(separator: ",")) state=\(state.rawValue)")
        }
        guard state == options.state else {
            say("\(kind.name): macOS did not make the window \(options.state.rawValue)", to: STDERR_FILENO)
            exit(1)
        }

        if kind == .fighter { fight = FightRules(home: realFrame(of: window)) }
        if let seconds = options.freezeSeconds {
            // Lets the window appear completely first.
            try? await Task.sleep(for: settings.time(.testAppsPauseBeforeFreezing))
            say("frozen for \(seconds) seconds")
            blockThisThread(for: .seconds(seconds), pause: settings.time(.testAppsPauseWhileFrozen))
            say("recovered")
        }
    }

    /// Waits until every window stays in one place. Test Reopener only watches. The others
    /// also ask for their position again if something moved them.
    private func settle() async {
        var rules = windows.map { _ in SettlingRule(readingsNeeded: settings.count(.testAppsEqualLooks)) }
        for _ in 0..<settings.count(.testAppsMostLooks) {
            try? await Task.sleep(for: settings.time(.testAppsPauseBetweenLooks))
            var areSettled = true
            for (index, wanted) in options.frames.enumerated() {
                let window = windows[index]
                let frame = realFrame(of: window)
                if rules[index].isSettled(at: frame) { continue }
                areSettled = false
                if window.staysWherePut, !frame.isClose(to: wanted) {
                    window.setFrame(appKitFrame(wanted), display: true)
                }
            }
            if areSettled { return }
        }
    }

    private func fightBack() {
        guard canGoBack,
            fight?.shouldReturn(from: windowListFrame(window.frame)) == true
        else { return }
        Task {
            try? await Task.sleep(for: settings.time(.testAppsPauseBeforeFightingBack))
            guard canGoBack, let home = fight?.home else {
                fight?.cancelReturn()
                return
            }
            let before = windowListFrame(window.frame)
            window.setFrame(appKitFrame(home), display: true)
            for line in fight?.returned(from: before, to: windowListFrame(window.frame)) ?? [] { say(line) }
        }
    }

    private var canGoBack: Bool { !isFullscreen && !window.isMiniaturized }

    private var state: WindowState {
        if NSApp.isHidden { return .hidden }
        if window.isMiniaturized { return .minimized }
        return isFullscreen ? .fullscreen : .normal
    }

    /// Where macOS shows the window. Only this window is looked up, and only its position is read.
    private func realFrame(of window: NSWindow) -> CGRect {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber))
        guard state == .normal,
            let bounds = (list as? [[String: Any]])?.first?[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds)
        else { return windowListFrame(window.frame) }
        return frame
    }

    // Changing coordinates works the same in both directions.
    private func appKitFrame(_ frame: CGRect) -> CGRect {
        frame.flipped(mainDisplayHeight: NSScreen.screens.first?.frame.height ?? 0)
    }

    private func windowListFrame(_ frame: CGRect) -> CGRect { appKitFrame(frame) }

    private func addQuitMenu() {
        let menu = NSMenu()
        menu.addItem(
            withTitle: "Quit \(kind.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = menu
        NSApp.mainMenu = NSMenu()
        NSApp.mainMenu?.addItem(item)
    }
}
