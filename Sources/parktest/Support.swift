import AppKit
import OmniparkCore

/// Why a test ended early. The cleanup is the same for all of them.
struct Stopped: Error { let reason: String }

/// Prints each line and adds it to the results log, so that the log is complete up to a kill. Never give it a window title.
@MainActor
final class Reporter {
    let url: URL?
    private let fd: Int32

    init(folder: URL) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let url = folder.appendingPathComponent("parktest-\(formatter.string(from: Date())).log")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
        self.url = fd >= 0 ? url : nil
    }

    func say(_ text: String) {
        puts(text)
        fflush(stdout)
        note(text)
    }

    /// Adds to the log only.
    func note(_ text: String) {
        guard fd >= 0 else { return }
        let line = Array("\(Date().formatted(.iso8601)) \(text)\n".utf8)
        _ = write(fd, line, line.count)
    }
}

/// Keeps two tests from running at once. The lock ends with the process, however it ends.
@MainActor
enum TestLock {
    private static var fd: Int32 = -1

    static func acquire(_ folders: Folders) -> Bool {
        try? FileManager.default.createDirectory(at: folders.state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        fd = open(folders.lock.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        return fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0
    }
}

/// Turns signals into a flag that the test checks, so that windows are returned before the program ends.
@MainActor
enum Signals {
    private(set) static var received: String?
    private static var sources: [any DispatchSourceSignal] = []
    /// NSApplication does not keep its delegate, so this does.
    private static let quitGuard = QuitGuard { received = received ?? "a request to quit" }

    static func install() {
        for (number, name) in [(SIGINT, "Ctrl-C"), (SIGTERM, "a request to quit"), (SIGHUP, "the terminal closing"), (SIGQUIT, "Ctrl-\\")] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { received = received ?? name } }
            source.resume()
            sources.append(source)
        }
        NSApplication.shared.delegate = quitGuard
        // Being suspended would strand the windows, and a closed terminal must not end the cleanup.
        signal(SIGTSTP, SIG_IGN)
        signal(SIGPIPE, SIG_IGN)
    }
}

/// A window that a test parks and returns.
@MainActor
protocol Subject {
    var label: String { get }
    var id: UInt32 { get }
    var original: CGRect { get }
    /// Moves the window without resizing it. False if it did not arrive.
    func move(to origin: CGPoint) throws -> Bool
    /// Puts the window back at its original position and size.
    func putBack() throws -> Bool
    /// Puts the window somewhere else, resizing it if needed.
    func place(_ frame: CGRect) throws -> Bool
}

/// One of parktest's own windows.
@MainActor
final class OwnWindow: Subject {
    let label: String
    let id: UInt32
    private(set) var original = CGRect.zero
    private let window: NSWindow

    init(index: Int, display: LiveDisplays.Display, isLarge: Bool) {
        label = "test window \(index + 1) (\(display.state.name))"
        let area = display.usable
        let size = CGSize(width: min(isLarge ? 1600 : 500, area.width * 0.9), height: min(isLarge ? 1000 : 400, area.height * 0.9))
        let frame = CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
                           width: size.width.rounded(), height: size.height.rounded())
        window = NSWindow(contentRect: .init(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled, .resizable], backing: .buffered,
                          defer: false)
        window.isReleasedWhenClosed = false
        window.title = "parktest \(index + 1)"
        window.contentView = NSTextField(labelWithString: "parktest window \(index + 1). It moves away and comes back by itself.")
        window.setFrame(Self.flip(frame), display: true)
        // In front, but without taking the keyboard away from what you are doing.
        window.orderFrontRegardless()
        id = UInt32(window.windowNumber)
    }

    func recordOriginal() -> Bool {
        guard let frame = WindowServer.frame(of: id) else { return false }
        original = frame
        return true
    }

    func move(to origin: CGPoint) -> Bool {
        window.setFrame(Self.flip(CGRect(origin: origin, size: Self.flip(window.frame).size)), display: true)
        return true
    }

    func putBack() -> Bool { place(original) }

    func place(_ frame: CGRect) -> Bool {
        window.setFrame(Self.flip(frame), display: true)
        return true
    }

    func close() { window.close() }

    private static func flip(_ r: CGRect) -> CGRect {
        Geometry.flip(r, mainDisplayHeight: CGDisplayBounds(CGMainDisplayID()).height)
    }
}

/// An existing window of another application.
@MainActor
struct AppWindow: Subject {
    let label: String
    let id: UInt32
    let original: CGRect
    let window: AXWindow

    func move(to origin: CGPoint) throws -> Bool {
        try window.place(CGRect(origin: origin, size: original.size), resize: false) {
            Geometry.isClose($0.origin, origin, tolerance: 40)
        }
    }

    func putBack() throws -> Bool { try place(original) }

    func place(_ frame: CGRect) throws -> Bool {
        // Resize only if needed: a window normally keeps its size, and some applications round it.
        try window.place(frame, resize: false) { Geometry.isClose($0, frame) }
            || window.place(frame, resize: true) { Geometry.isClose($0, frame) }
    }
}
