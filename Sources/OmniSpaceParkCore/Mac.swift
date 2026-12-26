import CoreGraphics
import OmniSpaceParkSettings
import Synchronization

public struct Application: Hashable, Sendable {
    public var pid: Int32
    public var name: String
    public var bundleID: String?
    public var isHidden: Bool
    /// Has no Dock icon, such as a menu bar application.
    public var isBackground: Bool

    public init(pid: Int32, name: String, bundleID: String?, isHidden: Bool, isBackground: Bool) {
        self.pid = pid
        self.name = name
        self.bundleID = bundleID
        self.isHidden = isHidden
        self.isBackground = isBackground
    }

}

extension [Application] {
    /// Those that run, each once.
    var windowManagers: [WindowManager] {
        WindowManager.allCases.filter { manager in
            contains { $0.bundleID.map(manager.bundleIDs.contains) == true }
        }
    }
}

/// A window that its application reports through Accessibility.
public struct AppWindow: Equatable, Sendable {
    public enum Kind: Sendable {
        case ordinary, minimized, fullscreen
        /// A dialog, a panel or a helper window.
        case other

        /// macOS can call an ordinary window a dialog while it is minimized or its application is hidden.
        public init(subrole: String?, isMinimized: Bool, isFullscreen: Bool, inHiddenApplication: Bool) {
            let isWindow = subrole == "AXStandardWindow" || inHiddenApplication && subrole == "AXDialog"
            self = if isMinimized { .minimized }
                else if !isWindow { .other }
                else if isFullscreen { .fullscreen }
                else { .ordinary }
        }
    }

    public var id: Int
    public var kind: Kind
    public var frame: CGRect
    /// Its number in the CoreGraphics list. Nil if it is not known.
    public var number: Int?

    public init(id: Int, kind: Kind, frame: CGRect, number: Int? = nil) {
        self.id = id
        self.kind = kind
        self.frame = frame
        self.number = number
    }
}

/// An entry in the CoreGraphics list of on-screen windows, front to back.
public struct ListedWindow: Equatable, Sendable {
    public var number: Int
    public var pid: Int32
    public var layer: Int
    public var alpha: Double
    public var frame: CGRect

    public init(number: Int, pid: Int32, layer: Int, alpha: Double, frame: CGRect) {
        self.number = number
        self.pid = pid
        self.layer = layer
        self.alpha = alpha
        self.frame = frame
    }
}

/// An entry that CoreGraphics has, but does not list as on the screen.
public struct OffScreenWindow: Equatable, Sendable {
    public var window: ListedWindow
    /// Whether it is open on a Space in view. False for a tab behind another one, and for a window that was
    /// closed, never shown or is on another Space. Nil if macOS refused to say, as it can for a window that has
    /// just closed.
    public var isOpenHere: Bool?

    public init(window: ListedWindow, isOpenHere: Bool?) {
        self.window = window
        self.isOpenHere = isOpenHere
    }
}

/// The application did not answer in time, or refused to.
public struct NoAnswer: Error {
    /// macOS did not let this program ask. Somebody can allow a terminal to control only some applications.
    public let isForbidden: Bool

    public init(isForbidden: Bool = false) { self.isForbidden = isForbidden }
}

/// What can be read. `--dry-run` gets nothing else, so it cannot move a window.
public protocol MacReader: Sendable {
    /// Whether the terminal may control at least one application.
    var isTrusted: Bool { get }
    /// The application that needs the permission, if it can be found.
    var terminalName: String? { get }
    var displays: [Display] { get }
    var applications: [Application] { get }

    func isRunning(_ application: Application) -> Bool
    /// Front to back.
    func windows(of application: Application) throws(NoAnswer) -> [AppWindow]
    /// The number of a window in the CoreGraphics list. Nil if it is not known. The application is asked, so
    /// this can take as long as any other request. Throws only if the terminal may not control the application.
    func number(of window: Int) throws(NoAnswer) -> Int?
    /// Nil if macOS gives no list.
    func listedWindows() -> [ListedWindow]?
    /// Can include a window that is wholly outside every display. Nil if macOS does not say.
    func offScreenWindows() -> [OffScreenWindow]?
    /// Whether a display was connected, disconnected or moved since `displays` was read.
    func displaysHaveChanged() -> Bool
}

/// A window that refuses a request causes no error. Reading its frame shows what happened.
public protocol Mac: MacReader {
    /// Asks again, because `applications` was read at the start.
    func isHidden(_ application: Application) throws(NoAnswer) -> Bool
    /// Reads the window again. Nil if it has closed.
    func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow?
    /// Nil if the window has closed.
    func frame(of window: Int) throws(NoAnswer) -> CGRect?
    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer)
    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer)
}

/// Remembers for the whole run that the displays changed, even if they are back as they were a moment later.
final class DisplayChanges: Sendable {
    private let mac: any MacReader
    private let seen = Mutex(false)

    init(_ mac: any MacReader) { self.mac = mac }

    func wereSeen() -> Bool {
        seen.withLock {
            $0 = $0 || mac.displaysHaveChanged()
            return $0
        }
    }
}
