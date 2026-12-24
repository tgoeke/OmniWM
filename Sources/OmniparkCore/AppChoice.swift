import CoreGraphics
import Foundation

struct ChosenWindow: Equatable, Sendable {
    var number: Int
    var pid: Int32
    var application: String
    var frame: CGRect
}

/// One window of each named application, or every reason why there is none.
struct AppChoice {
    private(set) var windows: [ChosenWindow] = []
    private(set) var problems: [String] = []

    @MainActor
    init(_ names: [String], on mac: any ParkingMac, displays: [ConnectedDisplay]) {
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
                    window.pid == application.pid && visible.reach(window.frame)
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
