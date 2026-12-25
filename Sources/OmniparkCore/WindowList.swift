import CoreGraphics

/// Compares the windows that applications report with the CoreGraphics list.
struct WindowList {
    /// Not even a small title bar with its buttons fits into less, so it is not a real window.
    static let smallest = CGSize(width: 40, height: 20)

    private(set) var depths: [Int: Int] = [:]
    /// Listed windows that no application reported.
    private(set) var unreported: [ListedWindow] = []
    /// Listed windows that were reported as something else than an ordinary window.
    private(set) var others: [ListedWindow] = []

    /// Each reported window accounts for one listed window at most, because several
    /// windows can be parked at the same place.
    init(_ listed: [ListedWindow], reported: [Application: [AppWindow]]) {
        var waiting = Dictionary(
            reported.map { ($0.key.pid, $0.value.filter { $0.kind != .minimized }) },
            uniquingKeysWith: { first, _ in first })
        for (depth, window) in listed.enumerated() {
            if let match = waiting[window.pid]?.firstIndex(where: { $0.frame.isClose(to: window.frame) }),
                let found = waiting[window.pid]?.remove(at: match)
            {
                depths[found.id] = depth
                if found.kind == .other { others.append(window) }
            } else {
                unreported.append(window)
            }
        }
    }
}

/// Windows out of reach that this command does not move. An application is listed once for each.
struct LeftBehind: Sendable {
    var unreported: [Application] = []
    /// Not reported either, but over a reported window that is out of reach too, as a sheet is.
    var maybeSheets: [Application] = []
    var dialogs: [Application] = []

    var isEmpty: Bool { unreported.isEmpty && maybeSheets.isEmpty && dialogs.isEmpty }

    init() {}

    init(_ list: WindowList, reported: [Application: [AppWindow]], displays: [Display]) {
        for (application, windows) in reported where !application.isHidden {
            func isLost(_ window: ListedWindow) -> Bool {
                window.pid == application.pid && window.isLost(on: displays)
            }
            let parents = windows.filter { $0.kind != .minimized && !displays.reach($0.frame) }.map(\.frame)
            for window in list.unreported where isLost(window) {
                // Windows parked at the same place are not sheets of each other.
                let isOverParent = parents.contains { $0.intersects(window.frame) }
                    && !parents.contains { $0.isClose(to: window.frame) }
                if isOverParent { maybeSheets.append(application) } else { unreported.append(application) }
            }
            dialogs += list.others.filter(isLost).map { _ in application }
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
