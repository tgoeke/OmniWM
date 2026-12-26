// Opens real test windows and checks criteria 1 to 9 of S1.01. Run it with `make live-check`.
// Usage: live-check FOLDER-WITH-THE-APPLICATIONS [--fullscreen]
// Exit status: 0 all passed, 1 a check failed, 2 some checks could not run.
import AppKit
import ApplicationServices

let idPrefix = "io.github.tgoeke.omnipark.test-"
let reopenerID = idPrefix + "reopener"
let savedPositionKey = "NSWindow Frame OmniparkTestReopener"
let words = ["Windows", "Frozen", "Fighter", "Reopener"]

var arguments = Array(CommandLine.arguments.dropFirst())
let withFullscreen = arguments.contains("--fullscreen")
arguments.removeAll { $0 == "--fullscreen" }
guard arguments.count == 1, FileManager.default.fileExists(atPath: arguments[0]) else {
    print("Usage: live-check FOLDER-WITH-THE-APPLICATIONS [--fullscreen]")
    exit(2)
}
let apps = URL(filePath: arguments[0])

/// Held until this program ends for any reason. Two checks at once would mix up what Test Reopener remembered.
let lock = {
    var folder = [CChar](repeating: 0, count: Int(PATH_MAX))
    confstr(_CS_DARWIN_USER_TEMP_DIR, &folder, folder.count)
    let path = String(decoding: folder.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    return open(path + "/omnipark-live-check.lock", O_RDWR | O_CREAT | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0o600)
}()
guard lock >= 0 else {
    print("Another live check is running, or its lock could not be made. Nothing was opened")
    exit(2)
}

var failures = 0
var notChecked = 0
var focusWasTaken = false
var fullscreenIsOpen = false

func report(_ criterion: Int, _ what: String, _ passed: Bool, _ detail: String = "") {
    if !passed { failures += 1 }
    print("\(passed ? "passed" : "FAILED")  \(criterion). \(what)\(detail.isEmpty ? "" : " (\(detail))")")
}

func skip(_ criterion: Int, _ what: String, _ reason: String) {
    notChecked += 1
    print("not run \(criterion). \(what) (\(reason))")
}

/// Waits, and notices if a test application becomes the active one.
@discardableResult
func wait(_ seconds: Double, until done: () -> Bool = { false }) -> Bool {
    let end = Date(timeIntervalSinceNow: seconds)
    while Date() < end {
        if done() { return true }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let active = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        if active.hasPrefix(idPrefix), !fullscreenIsOpen { focusWasTaken = true }
    }
    return done()
}

func isRunning(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

func parent(of pid: pid_t) -> pid_t? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout.size(ofValue: info))
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : nil
}

func rectangle(_ entry: [String: Any]) -> CGRect? {
    (entry[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
}

func same(_ a: CGRect?, _ b: CGRect?) -> Bool {
    guard let a, let b else { return false }
    return abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1
        && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
}

func text(_ frame: CGRect?) -> String {
    frame.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width)),\(Int($0.height))" } ?? "none"
}

/// What must be put back if the check is stopped.
var current: Run?

/// A running test application. Its output goes to a file, which is deleted at the end.
final class Run {
    let process = Process()
    private let bundleID: String
    /// The shell waits until the other end is closed, which also happens if this check ends for any reason.
    private let input = Pipe()
    private let outputFile = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID().uuidString)")
    private(set) var pid: pid_t = 0
    private(set) var window: CGWindowID = 0
    private(set) var frame: CGRect?
    private(set) var state = ""

    /// With `throughShell`, a shell starts the application, so that the shell can be killed.
    init(_ word: String, _ options: [String], throughShell: Bool = false) throws {
        let program = apps.appending(path: "Omnipark Test \(word).app/Contents/MacOS/omnipark-test-\(word.lowercased())")
        bundleID = idPrefix + word.lowercased()
        process.executableURL = throughShell
            ? URL(filePath: #filePath).deletingLastPathComponent().appending(path: "start-and-wait.sh") : program
        process.arguments = (throughShell ? [program.path] : []) + options
        process.standardInput = input
        FileManager.default.createFile(atPath: outputFile.path, contents: nil)
        process.standardOutput = try FileHandle(forWritingTo: outputFile)
        try process.run()
        current = self
        wait(8) { output.contains("opened ") || !process.isRunning }
        for line in output.split(separator: "\n") where line.hasPrefix("opened ") {
            for field in line.split(separator: " ") {
                let pair = field.split(separator: "=")
                guard pair.count == 2 else { continue }
                switch pair[0] {
                case "pid": pid = pid_t(pair[1]) ?? 0
                case "window": window = CGWindowID(pair[1]) ?? 0
                case "state": state = String(pair[1])
                case "frame":
                    let n = pair[1].split(separator: ",").compactMap { Double($0) }
                    if n.count == 4 { frame = CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) }
                default: break
                }
            }
        }
        // Nothing may be moved, quit or killed on the word of a program that names another one.
        if (throughShell ? parent(of: pid) : pid) != process.processIdentifier { pid = 0 }
        if pid != 0, !wait(2, until: { application != nil || !isRunning(pid) }) { pid = 0 }
        if pid == 0 {
            close()
            throw CocoaError(.executableNotLoadable)
        }
    }

    var output: String { (try? String(contentsOf: outputFile, encoding: .utf8)) ?? "" }
    /// Nil if the number belongs to something else by now.
    var application: NSRunningApplication? {
        guard pid != 0, let found = NSRunningApplication(processIdentifier: pid), found.bundleIdentifier == bundleID
        else { return nil }
        return found
    }

    private var listing: [String: Any]? {
        (CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]])?.first
    }
    var realFrame: CGRect? { listing.flatMap(rectangle) }
    var isOnScreen: Bool { listing?[kCGWindowIsOnscreen as String] as? Bool ?? false }

    var accessibleWindow: AXUIElement? {
        guard application != nil else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        return (copy(app, kAXWindowsAttribute) as? [AXUIElement])?.first
    }

    func move(to point: CGPoint) -> Bool {
        var point = point
        guard let window = accessibleWindow, let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }

    /// The same as choosing Quit in the application.
    func quit() -> Bool {
        _ = application?.terminate()
        return wait(3) { !process.isRunning }
    }

    func close() {
        if application != nil { kill(pid, SIGKILL) }
        try? input.fileHandleForWriting.close()
        // If it was started directly, it can be frozen.
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        wait(2) { !process.isRunning }
        if current === self { current = nil }
        try? FileManager.default.removeItem(at: outputFile)
    }
}

func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return value
}

func with(_ word: String, _ options: [String] = [], _ body: (Run) throws -> Void) rethrows {
    guard let run = try? Run(word, options) else {
        report(7, "Test \(word) opens", false, "it did not start")
        return
    }
    defer { run.close() }
    try body(run)
}

struct OtherWindow {
    var frame: CGRect
    /// Neither invisible nor a small helper that comes and goes while someone works.
    var looksReal: Bool
    var isInView: Bool
}

/// Every ordinary window that is not a test window. No names or titles are read. Nil if macOS gives no list.
func otherWindows() -> [Int: OtherWindow]? {
    let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }
    var windows: [Int: OtherWindow] = [:]
    for entry in list where entry[kCGWindowLayer as String] as? Int == 0 {
        guard let number = entry[kCGWindowNumber as String] as? Int,
            let owner = entry[kCGWindowOwnerPID as String] as? pid_t, let frame = rectangle(entry)
        else { continue }
        let application = NSRunningApplication(processIdentifier: owner)
        guard application?.bundleIdentifier?.hasPrefix(idPrefix) != true else { continue }
        windows[number] = OtherWindow(
            frame: frame,
            looksReal: application?.activationPolicy == .regular && frame.width >= 100 && frame.height >= 50
                && entry[kCGWindowAlpha as String] as? Double ?? 1 >= 0.1,
            isInView: entry[kCGWindowIsOnscreen as String] as? Bool == true)
    }
    return windows
}

func reportLabel(_ word: String, _ run: Run) {
    let what = "Test \(word) says that it is safe to close"
    guard trusted else { return skip(7, what, needsAccess) }
    let children = run.accessibleWindow.flatMap { copy($0, kAXChildrenAttribute) as? [AXUIElement] } ?? []
    report(7, what, children.contains {
        (copy($0, kAXValueAttribute) as? String)?.contains("safe to close") == true
    })
}

func forgetSavedPosition() {
    UserDefaults.standard.removePersistentDomain(forName: reopenerID)
}

/// What Test Reopener remembered before this check, which needs the same place.
let remembered = UserDefaults.standard.persistentDomain(forName: reopenerID)

func restoreSavedPosition() {
    forgetSavedPosition()
    if let remembered { UserDefaults.standard.setPersistentDomain(remembered, forName: reopenerID) }
    CFPreferencesAppSynchronize(reopenerID as CFString)
}

/// Ctrl-C and similar requests close the test application first, because it could still save its position.
let signals = [SIGINT, SIGTERM, SIGHUP].map { number in
    signal(number) { _ in }
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler {
        MainActor.assumeIsolated {
            current?.close()
            restoreSavedPosition()
            print("Stopped. The test windows are closed.")
            exit(2)
        }
    }
    source.resume()
    return source
}

let trusted = AXIsProcessTrusted()
let needsAccess = "the terminal may not control other applications"
guard let before = otherWindows() else {
    print("macOS gave no window list, so nothing was opened")
    exit(2)
}
let displays = NSScreen.screens.map { screen in
    CGRect(
        x: screen.frame.minX, y: NSScreen.screens[0].frame.height - screen.frame.maxY,
        width: screen.frame.width, height: screen.frame.height)
}
guard let rightmost = displays.max(by: { $0.maxX < $1.maxX }) else {
    print("No display was found")
    exit(2)
}
forgetSavedPosition()

// 1 and 3
let ordinary = CGRect(x: 160, y: 160, width: 420, height: 300)
let pastEdge = CGRect(x: rightmost.maxX - 20, y: rightmost.minY + 200, width: 420, height: 300)
let marker = "marker-\(UUID().uuidString)"
for (what, wanted) in [("in view", ordinary), ("past the right edge", pastEdge)] {
    with("Windows", ["--frame", text(wanted), "--title", marker]) { run in
        wait(1)  // Something may still move the window after it opens.
        report(
            1, "a window opens \(what)", same(run.frame, wanted) && same(run.realFrame, wanted),
            "wanted \(text(wanted)), printed \(text(run.frame)), real \(text(run.realFrame))")
        if what == "in view" {
            if trusted {
                let title = run.accessibleWindow.flatMap { copy($0, kAXTitleAttribute) as? String }
                report(3, "the chosen text is the title", title == marker)
            } else {
                skip(3, "the chosen text is the title", needsAccess)
            }
        }
    }
}

// 2
with("Windows", ["--state", "minimized"]) { run in
    wait(1)
    report(2, "minimized", run.state == "minimized" && !run.isOnScreen && run.application?.isHidden == false)
}
with("Windows", ["--state", "hidden"]) { run in
    wait(1)
    report(2, "hidden", run.state == "hidden" && !run.isOnScreen && run.application?.isHidden == true)
}
if withFullscreen {
    // Uses a display without the pointer, if there is one.
    let pointer = CGEvent(source: nil)?.location ?? .zero
    let display = displays.first { !$0.contains(pointer) } ?? rightmost
    let inside = CGRect(x: display.minX + 100, y: display.minY + 100, width: 420, height: 300)
    fullscreenIsOpen = true
    with("Windows", ["--state", "fullscreen", "--frame", text(inside)]) { run in
        wait(1)
        report(
            2, "fullscreen", run.state == "fullscreen" && run.realFrame?.width == display.width,
            "window \(text(run.realFrame)), display \(text(display))")
    }
    wait(2)
    fullscreenIsOpen = false
} else {
    // Left out on purpose, so it does not change the exit status.
    print("not run 2. fullscreen (add --fullscreen)")
}

// 4. A request to quit must wait until the application recovers.
with("Frozen", ["--freeze", "4"]) { run in
    let froze = wait(3) { run.output.contains("frozen") }
    let start = Date()
    wait(0.5)
    _ = run.application?.terminate()
    wait(2.5)
    let ignored = run.process.isRunning && !run.output.contains("recovered")
    let ended = wait(4) { !run.process.isRunning }
    let seconds = String(format: "%.1f", Date().timeIntervalSince(start))
    report(4, "ignores a request while frozen", froze && ignored)
    report(4, "answers it after recovering", ended && run.output.contains("recovered"), "ended after \(seconds) s")
}
with("Frozen", ["--freeze", "1"]) { run in
    report(4, "recovers without a request", wait(4) { run.output.contains("recovered") })
    reportLabel("Frozen", run)
}

// 5
if trusted {
    with("Fighter", ["--frame", text(ordinary)]) { run in
        var returns = 0
        for turn in 1...3 {
            guard run.move(to: CGPoint(x: 500 + turn * 40, y: 400)) else { break }
            if wait(3, until: { run.output.contains("moved back \(turn)\n") && same(run.realFrame, ordinary) }) {
                returns += 1
            }
        }
        wait(1)
        report(
            5, "goes back every time and counts",
            returns == 3 && !run.output.contains("moved back 4"), "\(returns) of 3")
    }
} else {
    skip(5, "goes back every time and counts", needsAccess)
}

// 6
let elsewhere = CGRect(x: 700, y: 420, width: 420, height: 300)
var lastFrame: CGRect?
with("Reopener", ["--frame", text(ordinary)]) { run in
    if trusted { _ = run.move(to: CGPoint(x: 260, y: 240)) }
    wait(1)
    lastFrame = run.realFrame
    report(6, "quits normally", run.quit())
}
with("Reopener", ["--frame", text(elsewhere)]) { run in
    wait(1)
    report(
        6, "opens where it was", run.output.contains("asked for the remembered position")
            && same(run.frame, lastFrame) && same(run.realFrame, lastFrame),
        "was \(text(lastFrame)), printed \(text(run.frame)), real \(text(run.realFrame))")
}
let saved = UserDefaults.standard.persistentDomain(forName: reopenerID) ?? [:]
report(9, "Test Reopener saves only its position", saved.keys.elementsEqual([savedPositionKey]))
forgetSavedPosition()

// 7 and 8
for word in words {
    let options = word == "Frozen" ? ["--freeze", "30"] : []
    guard let run = try? Run(word, options, throughShell: true) else {
        report(8, "Test \(word) closes when its starter ends", false, "it did not start")
        continue
    }
    let application = run.application
    report(
        7, "Test \(word) has its own name and ID",
        application?.localizedName == "Omnipark Test \(word)"
            && application?.bundleIdentifier == idPrefix + word.lowercased())
    var ready = true
    if word == "Frozen" {
        // Its label was checked above, because it cannot answer while frozen.
        ready = wait(3) { run.output.contains("frozen") }
    } else {
        reportLabel(word, run)
    }
    kill(run.process.processIdentifier, SIGKILL)
    let start = Date()
    let ended = wait(2) { !isRunning(run.pid) }
    let seconds = String(format: "%.1f", Date().timeIntervalSince(start))
    report(8, "Test \(word) closes when its starter ends", ready && ended, ready ? "\(seconds) s" : "it never froze")
    run.close()
}
let launch = Date()
with("Frozen", ["--freeze", "30", "--close-after", "5"]) { run in
    let froze = wait(3) { run.output.contains("frozen") }
    let ended = wait(6) { !run.process.isRunning }
    let seconds = Date().timeIntervalSince(launch)
    let normally = ended && run.process.terminationReason == .exit && run.process.terminationStatus == 0
    report(
        8, "a frozen application closes at the time limit", froze && normally && (5...7).contains(seconds),
        "froze: \(froze), ended normally: \(normally), after \(String(format: "%.1f", seconds)) s of 5")
}

// 9
report(9, "no test application took the focus", !focusWasTaken)
if let after = otherWindows() {
    let moved = before.filter { after[$0.key] != nil && !same(after[$0.key]?.frame, $0.value.frame) }.count
    report(9, "no other window moved", moved == 0, moved == 0 ? "" : "\(moved) moved. Did you move any yourself?")
    // One that was minimized or hidden is gone if macOS does not list it any more.
    let gone = before.filter { number, old in
        old.looksReal && (after[number] == nil || old.isInView && after[number]?.isInView == false)
    }.count
    report(
        9, "no other window was closed or hidden", gone == 0,
        gone == 0 ? "" : "\(gone) no longer there or in view. Did you close or hide any yourself?")
} else {
    skip(9, "no other window moved, closed or was hidden", "macOS gave no window list")
}
// Test Reopener may have saved its position again since it was forgotten above.
let withSettings = words.filter { word in
    let id = idPrefix + word.lowercased()
    let keys = Set((UserDefaults.standard.persistentDomain(forName: id) ?? [:]).keys)
    return !keys.subtracting(id == reopenerID ? [savedPositionKey] : []).isEmpty
}
report(9, "no other setting is saved", withSettings.isEmpty, withSettings.joined(separator: ", "))
restoreSavedPosition()

let stateFolder = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Saved Application State").path
if FileManager.default.fileExists(atPath: stateFolder) {
    let withState = words.filter {
        FileManager.default.fileExists(atPath: "\(stateFolder)/\(idPrefix)\($0.lowercased()).savedState")
    }
    report(9, "no window state is saved", withState.isEmpty, withState.joined(separator: ", "))
} else {
    skip(9, "no window state is saved", "this Mac has no Saved Application State folder to look in")
}

print("\(failures) failed, \(notChecked) not run")
exit(failures > 0 ? 1 : notChecked > 0 ? 2 : 0)
