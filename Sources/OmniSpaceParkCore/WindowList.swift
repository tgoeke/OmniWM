import CoreGraphics

/// Compares the windows that applications report with the CoreGraphics list.
struct WindowList {
    /// Not even a small title bar with its buttons fits into less, so it is not a real window.
    static let smallest = CGSize(width: 40, height: 20)

    /// Front to back.
    private(set) var reported: [(listed: ListedWindow, window: AppWindow)] = []
    /// Listed windows that no application reported.
    private(set) var unreported: [ListedWindow] = []

    /// Each reported window accounts for one listed window at most, because several
    /// windows can be parked at the same place.
    init(_ listed: [ListedWindow], reported: [Application: [AppWindow]]) {
        var waiting = Dictionary(reported.map { ($0.key.pid, $0.value) }, uniquingKeysWith: { first, _ in first })
        var found: [Int: AppWindow] = [:]
        func match(_ isSame: (AppWindow, ListedWindow) -> Bool) {
            for (depth, window) in listed.enumerated() where found[depth] == nil {
                guard let index = waiting[window.pid]?.firstIndex(where: { isSame($0, window) }) else { continue }
                found[depth] = waiting[window.pid]?.remove(at: index)
            }
        }
        match { $0.number == $1.number }
        // The place is only a guess, so a window with a number never gets another one's.
        match { $0.number == nil && $0.kind != .minimized && $0.frame.isClose(to: $1.frame) }
        for (depth, window) in listed.enumerated() {
            if let match = found[depth] { self.reported.append((window, match)) } else { unreported.append(window) }
        }
    }

    var depths: [Int: Int] {
        Dictionary(reported.enumerated().map { ($1.window.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// Windows out of reach that this command does not move. An application is listed once for each.
struct LeftBehind: Sendable {
    var unreported: [Application] = []
    /// Not reported either, but over a reported window that is out of reach too, as a sheet is.
    var maybeSheets: [Application] = []
    var dialogs: [Application] = []
    /// They were in reach, minimized, hidden or not open when the applications were asked.
    var lostMeanwhile: [Application] = []

    var isEmpty: Bool { unreported.isEmpty && maybeSheets.isEmpty && dialogs.isEmpty && lostMeanwhile.isEmpty }

    init() {}

    /// `known` has the numbers of the windows that were open when the applications were asked.
    init(_ list: WindowList, reported: [Application: [AppWindow]], known: Set<Int>, displays: [Display]) {
        for (application, windows) in reported {
            func isLost(_ window: ListedWindow) -> Bool {
                window.pid == application.pid && window.isLost(on: displays)
            }
            let parents = application.isHidden
                ? [] : windows.filter { $0.kind != .minimized && !displays.reach($0.frame) }.map(\.frame)
            for window in list.unreported where isLost(window) {
                // Windows parked at the same place are not sheets of each other.
                let isOverParent = parents.contains { $0.intersects(window.frame) }
                    && !parents.contains { $0.isClose(to: window.frame) }
                if isOverParent {
                    maybeSheets.append(application)
                } else if known.contains(window.number) {
                    unreported.append(application)
                } else {
                    lostMeanwhile.append(application)
                }
            }
            for (listed, window) in list.reported where isLost(listed) {
                if window.kind == .other {
                    dialogs.append(application)
                } else if application.isHidden || window.kind == .minimized || displays.reach(window.frame) {
                    lostMeanwhile.append(application)
                }
                // Any other one was out of reach before, so it is counted with the windows to move.
            }
        }
    }
}

extension ListedWindow {
    var looksReal: Bool {
        layer == 0 && alpha >= 0.1
            && frame.width >= WindowList.smallest.width && frame.height >= WindowList.smallest.height
    }

    /// Something wholly on a visible display is not lost, even if it is under the menu bar or the Dock.
    func isLost(on displays: [Display]) -> Bool {
        looksReal && !displays.reach(frame) && !displays.contains { !$0.isParking && frame.isInside($0.frame) }
    }
}
