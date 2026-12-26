import CoreGraphics
import Foundation
import OmniSpaceParkSettings

/// What a test measured.
struct ParkingResults {
    var stop: Stop?
    var windows: [TestedWindow]
    var areOwnWindows: Bool
    var appTrial: AppTrial?
    var start: [ConnectedDisplay]
    var end: [ConnectedDisplay]
    /// Displays that macOS did not describe completely at the end.
    var notCompared: [String]
    var shifts: [Shift]
    var isPutBackChosen: Bool
    var isGone: Bool
    /// Nil if it never reached its place.
    var parking: ConnectedDisplay?
    var gatherWindows: String
    /// What happened when the Mac slept.
    var sleepNotes: [String]
    /// Something that went wrong with the saved positions, or that still needs them.
    var savedNote: String?
    var changedSettings: [String]
    var ended: Duration
}

public struct ParkingReport: Equatable, Sendable {
    public let lines: [String]
    public let status: Int32
    /// Nothing was started.
    public let isRefusal: Bool

    public var text: String { lines.joined(separator: "\n") }

    init(lines: [String], status: Int32) {
        self.lines = lines
        self.status = status
        isRefusal = status == 2
    }

    static func refused(_ reasons: [String]) -> ParkingReport {
        ParkingReport(lines: reasons + ["No window was moved and no display was created."], status: 2)
    }

    /// The whole answer of `parktest settings`, and of any command that a bad settings file stops.
    public static func withoutMac(_ command: ParkingCommand, settings file: SettingsFile) -> ParkingReport? {
        if command == .settings { return ParkingReport(lines: file.list, status: file.problem == nil ? 0 : 2) }
        guard command != .restore, let problem = file.problem else { return nil }
        return refused([problem, "Run parktest settings to see every setting."])
    }

    func adding(_ more: [String], status: Int32? = nil) -> ParkingReport {
        ParkingReport(lines: lines + more, status: status ?? self.status)
    }

    /// For `parktest plan`, which only reads.
    @MainActor
    public static func plan(on mac: any ParkingMac) -> ParkingReport {
        let displays = mac.readings().last?.displays ?? []
        var lines = ["Physical displays:"]
        for display in displays.physical {
            lines.append("  \(display.name)\(display.isMain ? " (main)" : ""): \(display.state.text)")
        }
        let problem = String.problem(with: displays)
        if let place = ParkingPlace(beside: displays), problem == nil {
            lines.append(
                "The parking display would go \(place.frame.text). It would touch only the bottom right corner "
                    + "of \(place.neighbor.name).")
        }
        if let problem { lines.append(problem) }
        lines.append("Nothing was created or changed.")
        return ParkingReport(lines: lines, status: problem == nil ? 0 : 2)
    }

    init(_ results: ParkingResults) {
        let ends = results.end.arrangement
        let different = results.start.filter { ends[$0.key] != $0.state }
        let added = results.end.filter { display in !results.start.contains { $0.key == display.key } }
        let lost = results.windows.filter { $0.end != nil }
        let didStay = different.isEmpty && added.isEmpty
        let isFinal = results.isGone && results.notCompared.isEmpty
        let mayBeOurs = results.shifts.contains { $0.end == nil && ($0.step?.isOurs == true || $0.laterStep?.isOurs == true) }

        var lines: [String] = []
        if !didStay {
            lines.append("The physical displays are NOT the same as at the start:")
            for display in different {
                lines.append("  \(display.name): \(ends[display.key]?.text ?? "not connected")")
                lines.append("    At the start: \(display.state.text)")
            }
            lines += added.map { "  \($0.name): was not connected at the start" }
        }
        if let stop = results.stop { lines.append(stop.text) }
        if !didStay {
            let advice = "orrect the display settings in System Settings > Displays before you run anything else."
            lines.append(
                mayBeOurs
                    ? "This may be a result of the parking display. C\(advice)"
                    : "parktest did not undo this. If you did not make the change yourself, c\(advice)")
        }
        let putBack = "parktest then returns a display that macOS moves to exactly where it was."
        if results.stop == .displaysMoved && (!didStay || !isFinal) || mayBeOurs && !results.isPutBackChosen {
            lines.append("Once every display is where it was, you can run the test again with --put-back: \(putBack)")
        } else if isFinal, results.stop == .displaysMoved {
            lines.append(
                "Every display went back when the parking display was removed. To continue anyway, use "
                    + "--put-back: \(putBack)")
        } else if didStay, isFinal, results.stop == .putBackFailed {
            lines.append("Every display is back where it was.")
        }
        if !results.notCompared.isEmpty {
            lines.append(
                "macOS did not describe every display at the end, so this comparison is incomplete: "
                    + "\(results.notCompared.joined(separator: ", ")). Run parktest plan now to check.")
        }
        if !lost.isEmpty {
            let names = Set(lost.map(\.window.application)).sorted().joined(separator: ", ")
            lines.append("Not every window returned to its place: \(names). Look for it, or run \(results.gatherWindows)")
        }
        let staying = results.windows.filter(\.canStay)
        lines += staying.compactMap { window in
            window.final.map { .leftInView(window.window.application, window: window.window.number, times: window.selfMoves.count, at: $0) }
        }
        let leftovers = results.appTrial?.leftovers ?? []
        lines += leftovers
        if let note = results.savedNote { lines.append(note) }
        if !results.isGone {
            lines.append(
                "The parking display is still there. macOS should remove it when parktest ends, and a physical "
                    + "display can still move then. Run parktest plan now to check the displays.")
        }

        lines += results.sleepNotes

        if let trial = results.appTrial {
            lines += trial.lines(wasCut: results.stop != nil)
        } else {
            lines.append("1. Did the windows stay where they were put?")
            lines += results.windows.map { "  \($0.label(isOwn: results.areOwnWindows)): \($0.stayText)" }
            lines.append("2. Did the windows return to their place, at the right size?")
            lines += results.windows.map { "  \($0.label(isOwn: results.areOwnWindows)): \($0.returnText)" }
        }
        lines.append("3. Did the physical displays stay where they were?")
        for display in results.start {
            let shifts = results.shifts.filter { $0.original.key == display.key }
            if shifts.isEmpty {
                lines.append("  \(display.name): yes\(results.isGone ? "" : ", while the parking display was there")")
            }
            lines += shifts.map { "  \(display.name): no, \($0.text(ended: results.ended))" }
        }
        if didStay, isFinal {
            lines.append(
                "All physical displays are the same as at the start: position, resolution and refresh rate.")
        }

        let givenName = results.parking.flatMap { $0.hasName ? $0.name : nil }
        let hasRightName = givenName == nil || givenName == ParkingDisplay.name
        if results.parking != nil {
            let name = givenName.map {
                "macOS listed it as \($0)\(hasRightName ? "" : ", not as \(ParkingDisplay.name)")"
            } ?? "macOS gave this program no name for it. Look in System Settings > Displays during a test. It has"
            lines.append(
                "Parking display: \(name)\(givenName == nil ? " " : ", ")vendor \(ParkingDisplay.vendor), product \(ParkingDisplay.product), "
                    + "serial \(ParkingDisplay.serial).")
        }
        if results.shifts.contains(where: \.wasPutBack) {
            lines.append("The put-back lasts only until parktest ends. Run parktest plan now to check the displays.")
        }

        lines += results.changedSettings
        self.lines = lines
        isRefusal = false
        let areAllYes = results.shifts.allSatisfy(\.isOnlySleep) && didStay && lost.isEmpty && staying.isEmpty && results.savedNote == nil && isFinal && hasRightName
            && leftovers.isEmpty
            && results.windows.allSatisfy { ($0.hiddenSince == nil || $0.didStay) && $0.sizeOnReturn == nil }
        let isMeasured = results.appTrial?.isMeasured ?? true
        status = !areAllYes ? 1 : results.stop == nil && isMeasured ? 0 : 2
    }
}

extension TestedWindow {
    func label(isOwn: Bool) -> String { "\(isOwn ? "Test window" : window.application) from \(home.name)" }
}

extension String {
    static func isRunning(_ manager: WindowManager) -> String {
        "\(manager.rawValue) is running, and it would move the windows. Quit \(manager.rawValue) first."
    }

    static func savedNotDeleted(_ path: String) -> String { "The saved positions could not be deleted. Delete this file: \(path)" }

    /// Nobody knows what is in it now, so it must not be deleted.
    static func savedReplaced(_ path: String) -> String {
        "The file with the saved positions was changed, replaced or moved meanwhile, so it was left as it is: \(path)"
    }

    static let savedDamaged = "The saved positions are damaged."
    static let savedBeforeRestart = "The Mac has restarted since the positions were saved, so they fit no open window."
    static let macStartUnknown = "macOS did not say when it started, so the saved windows cannot be told apart from others."
    static let testWindowOpen = "A test window of the last test may still be open, so its place is still saved. If it does not "
        + "close by itself, quit its application. Then run parktest restore again."

    /// `ospark-check` reads this line.
    static func leftInView(_ application: String, window: Int, times: Int, at frame: CGRect) -> String {
        "\(application) moved its window \(window) back by itself \(times) times, so it was left there. It is in view \(frame.text)."
    }

    static let notShown = "it is minimized, or its application is hidden"
    static let notReported = "The application does not report it, so it is on another Space, or closed but kept"

    static let noPlaceGiven = "macOS did not say where it is"

    static let noPlace = "There is no place for the parking display, because macOS listed no display."

    /// Why no parking display can be added beside these displays.
    static func problem(with displays: [ConnectedDisplay]) -> String? {
        if let taken = displays.first(where: \.hasParkingNumbers) { return numbersTaken(by: taken) }
        if let display = displays.first(where: { !$0.hasMode }) {
            return "macOS did not give the resolution of \(display.name), so it could not be compared. Try again."
        }
        return ParkingPlace(beside: displays) == nil ? noPlace : nil
    }

    static func numbersTaken(by display: ConnectedDisplay) -> String {
        "\(display.name), \(display.frame.text), already has the numbers of the parking display."
    }
}

extension Stop {
    fileprivate var text: String {
        switch self {
        case .notSaved: "The positions of the windows could not be saved, so no window was moved."
        case .slept: "The Mac slept, so the test stopped."
        case .unsteadyAfterSleep(let waited):
            "The displays did not become steady within \(waited.plainText) after the Mac woke, so the test stopped."
        case .requested: "The test was stopped early."
        case .displaysMoved: "macOS moved a physical display because of the parking display, so the test stopped."
        case .displaysMovedDuringInput:
            "A physical display moved while the mouse or the keyboard was used. You may have moved it yourself, so "
                + "it was not put back and the test stopped."
        case .putBackFailed: "A physical display could not be returned to its place, so the test stopped."
        case .displaysChanged: "A physical display was connected, disconnected or changed, so the test stopped."
        case .displaysUnsteady: "The displays kept changing, so the test stopped."
        case .displaysNotListed: "macOS did not list the displays any more, so the test stopped."
        case .notCreated: "macOS did not create the parking display."
        case .neverAppeared: "The parking display was created, but macOS did not list it."
        case .wrongNumbers: "macOS gave the parking display other numbers, so the test stopped."
        case .notPlaced: "macOS refused to place the parking display."
        case .misplaced(let frame): "macOS put the parking display somewhere else, \(frame.text), so the test stopped."
        case .mirrored: "macOS made the parking display a mirror, so the test stopped."
        case .parkingDisplayChanged: "The parking display moved or disappeared, so the test stopped."
        case .windowNotOpened(let display): "macOS did not open a test window on \(display)."
        case .noAnswer(let application): "\(application) did not answer, so the test stopped."
        case .appNotOpened(let application): "\(application) did not open its window, so the test stopped."
        case .windowClosed(let application): "The window of \(application) was closed, so the test stopped."
        case .notHidden(let application): "The window of \(application) could not be hidden, so the test stopped."
        case .didNotQuit(let application): "\(application) did not quit normally, so the test stopped."
        case .didNotReopen(let application): "\(application) did not open again, so the test stopped."
        }
    }
}

extension TestedWindow {
    fileprivate var didStay: Bool { hiddenSince != nil && !wasUnseen && drift <= 1 && changedSize == nil && seenOn.isEmpty }

    fileprivate var stayText: String {
        guard parkedAt != nil else { return "not tested" }
        guard let hiddenSince, let hiddenUntil else { return wasUnseen ? "it was \(unseenText)" : "not measured" }
        let time = "measured for \((hiddenUntil - hiddenSince).text)"
        let place = drift <= 1 ? "within 1 point of its place" : "up to \(drift.text) points from its place"
        let view = seenOn.isEmpty
            ? "no part on a physical display" : "a part of it was on \(seenOn.sorted().joined(separator: ", "))"
        let size = changedSize.map { ", its size changed from \(window.frame.size.text) to \($0.text)" } ?? ""
        return "\(didStay ? "yes" : "no"), \(place)\(size), \(view), \(time)\(wasUnseen ? ", \(end?.isGone == true ? "then" : "and for a time") it was \(unseenText)" : "")"
    }

    private var unseenText: String { end?.isGone == true ? "closed" : "closed, minimized or hidden, or macOS did not say where it was" }

    fileprivate var returnText: String {
        guard parkedAt != nil || end != nil || sizeOnReturn != nil else { return "not tested" }
        guard let sizeOnReturn else { return placeText }
        return "\(placeText). On the way back, its size was \(sizeOnReturn.text)"
    }

    private var placeText: String {
        let original = "At the start: \(window.frame.text), scale \(home.state.scale.text)x"
        guard hasReturned, let final else {
            let place = final.map { "it is \($0.text)" }
            let hasLeft = selfMoves.isGivenUp && final != nil
            switch end {
            case .notShown: return "no, \(String.notShown). \(original)"
            case .notReported: return "no, \(place ?? "it is out of reach"). \(String.notReported). \(original)"
            case .noAnswer: return "no, \(place ?? "it is not known where it is"). The application did not answer. \(original)"
            case .noPlace: return "no, \(String.noPlaceGiven). \(original)"
            case .open where final?.isWithinOnePoint(of: target) == true:
                let doubt = parkedAt != nil && !wasAskedBack
                    ? "its application did not answer the request to return it, so it can still move"
                    : "macOS did not confirm that a display shows it there"
                return "not certain, \(place ?? ""), but \(doubt). \(original)"
            case .open where hasLeft, nil where hasLeft:
                return "no, \(place ?? ""). It moved away by itself \(selfMoves.count.times("time")) after it was back. \(original)"
            case .open where wasTaken:
                return "no, \(place ?? ""). It was back, and was then moved during a click or a key press. \(original)"
            case .open, .gone, nil: return "no, \(place ?? "it was closed"). \(original)"
            }
        }
        if final.isWithinOnePoint(of: window.frame) {
            return final.isWithinOnePoint(of: target)
                ? "yes, \(final.text). \(original)"
                : "yes, \(final.text), but its display changed, so this can be another place on that display. \(original)"
        }
        return "its display changed, so it is now \(final.text). Its original place is not saved any more. \(original)"
    }
}

extension Shift {
    fileprivate func text(ended: Duration) -> String {
        let change: String
        if let seen {
            let x = seen.frame.minX - original.frame.minX
            let y = seen.frame.minY - original.frame.minY
            change = seen.isOnlyMoved(from: original.state)
                ? "moved by \(x.text) across and \(y.text) down" : "changed to \(seen.text)"
        } else {
            change = "not listed by macOS"
        }
        let cause = (step?.text ?? "while parktest was changing no display")
            + (laterStep.map { " and again \($0.text)" } ?? "")
        let time = "for \(((end ?? ended) - start).text)"
        let result = end == nil ? "and it has not gone back" : wasPutBack ? "then it was put back" : "then it went back by itself"
        return "\(change) \(cause), \(time), \(result)"
    }
}

extension DisplayStep {
    fileprivate var text: String {
        switch self {
        case .adding: "while the parking display was added"
        case .placing: "while the parking display was placed"
        case .removing: "while the parking display was removed"
        case .sleeping: "while the Mac slept or woke"
        }
    }
}

extension ConnectedDisplay.State {
    var text: String {
        let scale = pixels == .zero ? "not reported" : "\(self.scale.text)x"
        let refresh = refreshRate > 0 ? "\(CGFloat(refreshRate).text) Hz" : "refresh rate not reported"
        return "\(frame.text), scale \(scale), \(refresh)\(isMirror ? ", mirrored" : "")"
    }
}

extension CGRect {
    var text: String { "at (\(minX.text), \(minY.text)), \(size.text)" }
}

extension CGSize {
    var text: String { "\(width.text) x \(height.text) points" }
}

extension Double {
    fileprivate var text: String { CGFloat(self).text }
}

extension CGFloat {
    var text: String {
        let rounded = (self * 100).rounded() / 100
        // An application can report any number, also one that is too large for an Int.
        return Int(exactly: rounded).map(String.init) ?? "\(rounded)"
    }
}

extension Duration {
    var text: String { String(format: "%.1f seconds", inSeconds) }
    var exactText: String { String(format: "%.2f seconds", inSeconds) }
}
