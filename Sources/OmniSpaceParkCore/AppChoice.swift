import CoreGraphics
import Foundation

struct ChosenWindow: Equatable, Sendable {
    var number: Int
    var pid: Int32
    var application: String
    var frame: CGRect
}

/// One window of each named application, or every window but those of the terminal. Otherwise every reason why not.
struct AppChoice {
    private(set) var windows: [ChosenWindow] = []
    private(set) var problems: [String] = []
    /// The application of each window in view that `--all` cannot hide.
    private var leftOut: [String] = []
    /// The application of each window that is partly in view, but with no usable piece on any display.
    private var outOfReach: [String] = []

    @MainActor
    init(_ names: [String]?, on mac: any ParkingMac, displays: [ConnectedDisplay], pause: Duration) {
        guard let names else {
            // A window that is still moving has two different places for a moment.
            if chooseAll(on: mac, displays: displays) {
                mac.wait(pause)
                (windows, problems, leftOut, outOfReach) = ([], [], [], [])
                _ = chooseAll(on: mac, displays: displays)
            }
            func say(_ reason: String, _ names: [String]) {
                guard !names.isEmpty else { return }
                let counts = Dictionary(grouping: names, by: \.self).map { "\($0.key) (\($0.value.count))" }.sorted()
                mac.say("Not hidden, because \(reason): \(counts.joined(separator: ", ")).")
            }
            say("they are not ordinary windows or could not be identified", leftOut)
            say("no display shows a usable piece of them. gather-windows can bring them back", outOfReach)
            return
        }
        var chosen: [Application] = []
        var isAnyMissing = false
        for name in names {
            let matches = Self.matches(name, in: mac.applications)
            if matches.isEmpty {
                problems.append("\(name) is not open.")
                isAnyMissing = true
            } else if matches.count > 1 {
                let ids = Set(matches.compactMap(\.bundleID)).sorted()
                problems.append(
                    ids.count > 1
                        ? "\(name) could be more than one application. Use one of these: \(ids.joined(separator: ", "))."
                        : "\(name) is open \(matches.count) times. Quit all but one.")
            } else if !chosen.contains(matches[0]) {
                chosen.append(matches[0])
            }
        }
        if isAnyMissing {
            let open = Set(mac.applications.filter { !$0.isBackground }.map(\.name)).sorted()
            problems.append("Open applications: \(open.joined(separator: ", ")).")
        }

        guard let listed = mac.listedWindows() else {
            problems.append("macOS gave no window list.")
            return
        }
        let visible = mac.usableDisplays(displays)
        for application in chosen {
            do {
                let ordinary = try mac.windows(of: application).filter { $0.kind == .ordinary }
                let front = listed.first { window in
                    window.pid == application.pid && visible.haveInView(window.frame)
                        && ordinary.contains { $0.id == window.number && $0.frame.isWithinOnePoint(of: window.frame) }
                }
                if let front, !application.isHidden {
                    windows.append(
                        ChosenWindow(
                            number: front.number, pid: application.pid, application: application.name, frame: front.frame))
                } else {
                    problems.append("\(application.name) has no ordinary window in view.")
                }
            } catch {
                problems.append("\(application.name) did not answer.")
            }
        }
    }

    /// Front to back. Dialogs, minimized and fullscreen windows stay where they are, as in `gather-windows`.
    @MainActor
    /// True if another look can help.
    private mutating func chooseAll(on mac: any ParkingMac, displays: [ConnectedDisplay]) -> Bool {
        guard let terminal = mac.terminalPid else {
            problems.append("The application that runs this command was not found, so its windows could not be left out.")
            return false
        }
        guard let listed = mac.listedWindows() else {
            problems.append("macOS gave no window list.")
            return false
        }
        let visible = mac.usableDisplays(displays)
        // Menu bars and the like are on other layers.
        let others = listed.filter { $0.layer == 0 && $0.alpha > 0 && $0.pid != terminal && $0.pid != mac.pid }
        let inView = others.filter { visible.haveInView($0.frame) }
        var chosen: [Int: ChosenWindow] = [:]
        for application in mac.applications where !application.isHidden && inView.contains(where: { $0.pid == application.pid }) {
            do {
                for window in try mac.windows(of: application) where window.kind == .ordinary {
                    guard let shown = inView.first(where: { $0.number == window.id && $0.pid == application.pid }),
                        window.frame.isWithinOnePoint(of: shown.frame)
                    else { continue }
                    chosen[shown.number] = ChosenWindow(
                        number: shown.number, pid: application.pid, application: application.name, frame: shown.frame)
                }
            } catch {
                problems.append("\(application.name) did not answer.")
            }
        }
        windows = inView.compactMap { chosen[$0.number] }
        for window in inView where chosen[window.number] == nil {
            guard let application = mac.applications.first(where: { $0.pid == window.pid && !$0.isHidden }) else { continue }
            leftOut.append(application.name)
        }
        for window in others where window.looksReal && !visible.haveInView(window.frame) {
            guard visible.contains(where: { $0.usable.covers(window.frame) }),
                let application = mac.applications.first(where: { $0.pid == window.pid && !$0.isHidden && !$0.isBackground })
            else { continue }
            outOfReach.append(application.name)
        }
        if windows.isEmpty, problems.isEmpty { problems.append("No ordinary window is in view.") }
        return !leftOut.isEmpty || !outOfReach.isEmpty
    }

    /// A bundle ID comes before a name, and an application in the Dock before a background one.
    private static func matches(_ name: String, in applications: [Application]) -> [Application] {
        func isSame(_ other: String?) -> Bool { other?.caseInsensitiveCompare(name) == .orderedSame }
        let byID = applications.filter { isSame($0.bundleID) }
        guard byID.isEmpty else { return byID }
        let byName = applications.filter { isSame($0.name) }
        let inDock = byName.filter { !$0.isBackground }
        return inDock.isEmpty ? byName : inDock
    }
}
