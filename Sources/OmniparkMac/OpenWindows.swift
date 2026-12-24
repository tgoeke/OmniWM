import CoreGraphics
import Foundation
import OmniparkCore

private typealias Connection = @convention(c) () -> Int32
private typealias IsOrderedIn = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Bool>) -> CGError
private typealias CopyDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
private typealias CopyWindowSpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

private func find<Function>(_ name: String, as type: Function.Type) -> Function? {
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    return dlsym(everywhere, name).map { unsafeBitCast($0, to: type) }
}

/// Tells an open window beyond the displays from a tab, a closed window, a helper window or one on another
/// Space. The public window list gives all of them, and says of each only that it is not on the screen.
/// Private and only for reading, because there is no public equivalent. Looked up when the program runs.
struct OpenWindows {
    private let connection: Int32
    private let isOrderedIn: IsOrderedIn
    private let copyWindowSpaces: CopyWindowSpaces
    private let spacesInView: Set<Int>

    /// Nil if macOS does not have these functions or gives no answer.
    init?() {
        guard let connect = find("SLSMainConnectionID", as: Connection.self),
            let isOrderedIn = find("SLSWindowIsOrderedIn", as: IsOrderedIn.self),
            let copyDisplaySpaces = find("SLSCopyManagedDisplaySpaces", as: CopyDisplaySpaces.self),
            let copyWindowSpaces = find("SLSCopySpacesForWindows", as: CopyWindowSpaces.self)
        else { return nil }
        connection = connect()
        self.isOrderedIn = isOrderedIn
        self.copyWindowSpaces = copyWindowSpaces
        let displays = copyDisplaySpaces(connection)?.takeRetainedValue() as? [NSDictionary] ?? []
        spacesInView = Set(displays.compactMap { ($0["Current Space"] as? NSDictionary)?["id64"] as? Int })
        guard !spacesInView.isEmpty else { return nil }
    }

    /// Nil if the window has closed.
    func look(at window: ListedWindow) -> OffScreenWindow? {
        var isOpen = false
        guard isOrderedIn(connection, CGWindowID(window.number), &isOpen) == .success else { return nil }
        guard isOpen else { return OffScreenWindow(window: window, isOpen: false, isOnAnotherSpace: false) }
        // 7 asks for every kind of Space.
        let spaces = copyWindowSpaces(connection, 7, [window.number] as CFArray)?.takeRetainedValue() as? [Int]
        return OffScreenWindow(
            window: window, isOpen: true,
            isOnAnotherSpace: spaces.map { !$0.isEmpty && spacesInView.isDisjoint(with: $0) } ?? false)
    }
}
