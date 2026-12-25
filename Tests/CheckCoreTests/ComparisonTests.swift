import Foundation
import Testing

@testable import CheckCore

@Suite struct ComparisonTests {
    private func window(
        _ number: Int, _ application: String = "Notes", x: Double = 100, width: Double = 800, onScreen: Bool = true,
        isTest: Bool = false, alpha: Double = 1, pid: Int32 = 7
    ) -> Window {
        Window(
            number: number, pid: pid, application: application, isTest: isTest, isOnScreen: onScreen, alpha: alpha,
            frame: CGRect(x: x, y: 100, width: width, height: 600))
    }

    private func compare(_ before: [Window], _ after: [Window]) -> CheckReport {
        Comparison(before: before, after: after).report
    }

    @Test func nothingMoved() {
        let windows = [window(1), window(2, "Mail")]
        #expect(
            compare(windows, windows.reversed()) == CheckReport(lines: ["No window moved or changed size."], status: 0))
    }

    @Test func namesTheApplicationThatMoved() {
        let report = compare([window(1), window(2, "Mail")], [window(1, x: 100.5), window(2, "Mail", width: 700)])
        #expect(report.lines == [
            "Moved or changed size:",
            "  Notes: 100,100 800 x 600 to 100.5,100 800 x 600",
            "  Mail: 100,100 800 x 600 to 100,100 700 x 600",
        ])
        #expect(report.status == 1)
    }

    @Test func aWindowThatIsNotInViewCanMoveToo() {
        #expect(compare([window(1, onScreen: false)], [window(1, x: 200, onScreen: false)]).status == 1)
    }

    @Test func openingAndClosingAreNotMoves() {
        let report = compare([window(1), window(2, "Mail")], [window(1), window(3, "Safari", x: 400)])
        #expect(report.lines == [
            "No window moved or changed size.",
            "Closed, not counted as moved: Mail 1",
            "Opened, not counted as moved: Safari 1",
        ])
        #expect(report.status == 0)
    }

    @Test func aNumberThatIsUsedAgainIsAnotherWindow() {
        let report = compare([window(1, "Mail", pid: 7)], [window(1, "Safari", x: 500, pid: 8)])
        #expect(report.status == 0)
        #expect(report.lines.contains("Closed, not counted as moved: Mail 1"))
        #expect(report.lines.contains("Opened, not counted as moved: Safari 1"))
    }

    @Test func hidingAndShowingAreNotMoves() {
        let report = compare(
            [window(1), window(2, "Mail", onScreen: false)], [window(1, onScreen: false), window(2, "Mail")])
        #expect(report.lines == [
            "No window moved or changed size.",
            "No longer in view, not counted as moved: Notes 1",
            "Now in view, not counted as moved: Mail 1",
        ])
        #expect(report.status == 0)
    }

    @Test func testApplicationsAreListedSeparately() {
        let report = compare(
            [window(1), window(2, "Omnipark Test Windows", isTest: true)],
            [window(1), window(2, "Omnipark Test Windows", x: 0, isTest: true)])
        #expect(report.lines == [
            "No window moved or changed size.",
            "Test applications:",
            "  Omnipark Test Windows: 100,100 800 x 600 to 0,100 800 x 600",
        ])
        #expect(report.status == 0)
    }

    @Test func aSmallWindowCanMoveToo() {
        let report = compare([window(1, width: 80)], [window(1, x: 200, width: 80)])
        #expect(report.lines == ["Moved or changed size:", "  Notes: 100,100 80 x 600 to 200,100 80 x 600"])
        #expect(report.status == 1)
    }

    @Test func thingsThatAreNotReallyWindowsDoNotCount() {
        let before = [window(1, alpha: 0), window(2, width: 40), window(3, onScreen: false), window(4, width: 0)]
        // Small helpers come and go while someone works, so they are not listed.
        #expect(compare(before, [window(1, x: 5, alpha: 0), window(4, x: 5, width: 0)]).lines.count == 1)
    }

    /// The sizes are from a Mac with four displays.
    @Test func menuBarsThatAreNotInViewAreLeftOut() {
        let main = CGRect(x: 0, y: 0, width: 3360, height: 1890)
        let right = CGRect(x: 3360, y: -1079, width: 1692, height: 3008)
        func strip(_ x: Double, _ y: Double, _ width: Double, height: Double = 30, onScreen: Bool = false) -> Window {
            var window = window(1, onScreen: onScreen)
            window.frame = CGRect(x: x, y: y, width: width, height: height)
            return window
        }
        func report(_ before: Window, _ after: Window, displaysBefore: [CGRect]) -> CheckReport {
            compare(
                [before].markingMenuBars(on: displaysBefore), [after].markingMenuBars(on: [main, right]))
        }
        // A display came, and the menu bar went to it. Or macOS left one behind when a display went.
        for before in [strip(0, 0, 3360), strip(-2160, -1890, 2160)] {
            #expect(report(before, strip(3360, -1079, 1692), displaysBefore: [main])
                == CheckReport(lines: ["No window moved or changed size."], status: 0))
        }
        // Everything else still counts.
        for (before, after) in [
            (strip(0, 0, 80), strip(5, 0, 80)), (strip(0, 100, 3360), strip(0, 130, 3360)),
            (strip(0, 0, 3360, height: 600), strip(0, 9, 3360, height: 600)),
            (strip(0, 0, 3360, onScreen: true), strip(0, 9, 3360, onScreen: true)),
            // A toolbar that was hidden or shown in between.
            (strip(0, 0, 3360, height: 40), strip(0, 500, 3360, height: 40, onScreen: true)),
            (strip(0, 500, 3360, height: 40, onScreen: true), strip(0, 0, 3360, height: 40)),
        ] { #expect(report(before, after, displaysBefore: [main, right]).status == 1) }
    }

    // MARK: Saved positions

    private let path = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID().uuidString)").path

    private var lockPath: String { "\(path).lock" }

    /// Runs `compare`, and gives the report or what went wrong.
    @MainActor private func compareSaved(
        with windows: [Window]?, isShown: Bool = true, during: () -> Void = {}
    ) -> Result<CheckReport, SavedPositions.Problem> {
        var report: CheckReport?
        do {
            try SavedPositions(path: path).compare(with: { windows }) {
                report = $0
                during()
                return isShown
            }
        } catch { return .failure(error) }
        return report.map { .success($0) } ?? .failure(.nothingSaved)
    }

    @MainActor @Test func savedPositionsArePrivateAndDeleted() throws {
        defer { [path, lockPath].forEach { unlink($0) } }
        let saved = SavedPositions(path: path)
        let windows = [window(1, x: 0.1), window(2, isTest: true)]
        #expect(compareSaved(with: windows) == .failure(.nothingSaved))
        try saved.save([])
        try saved.save(windows)
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(try compareSaved(with: windows).get().status == 0)
        #expect(!FileManager.default.fileExists(atPath: path))

        try Data("damaged".utf8).write(to: URL(filePath: path))
        // Another version may still be able to read it.
        #expect(compareSaved(with: windows) == .failure(.unreadable))
        #expect(FileManager.default.fileExists(atPath: path))
        try saved.save(windows)
        #expect(try compareSaved(with: windows).get().status == 0)
    }

    @MainActor @Test func savedPositionsAreKeptIfNothingWasCompared() throws {
        defer { [path, lockPath].forEach { unlink($0) } }
        try SavedPositions(path: path).save([window(1)])
        #expect(compareSaved(with: nil) == .failure(.noWindowList))
        #expect(try compareSaved(with: [window(1, x: 5)]).get().status == 1)
    }

    @MainActor @Test func savedPositionsAreKeptIfTheReportWasNotShown() throws {
        defer { [path, lockPath].forEach { unlink($0) } }
        try SavedPositions(path: path).save([window(1)])
        #expect(try compareSaved(with: [window(1, x: 5)], isShown: false).get().status == 1)
        #expect(try compareSaved(with: [window(1, x: 5)]).get().status == 1)
        #expect(compareSaved(with: []) == .failure(.nothingSaved))
    }

    /// While one side holds the lock, the other must not touch the file.
    @MainActor @Test func savingAndDeletingWaitForEachOther() async throws {
        defer { [path, lockPath].forEach { unlink($0) } }
        let saved = SavedPositions(path: path)
        /// Holds the lock for a moment, and says whether the file was there at the end of it.
        func holdTheLock() -> Task<Bool, Never> {
            let lock = open(lockPath, O_RDWR | O_CREAT | O_EXLOCK, 0o600)
            return Task.detached { [path] in
                try? await Task.sleep(for: .milliseconds(300))
                defer { close(lock) }
                return FileManager.default.fileExists(atPath: path)
            }
        }
        var isThere = holdTheLock()
        try saved.save([window(1)])
        #expect(await !isThere.value)
        #expect(try compareSaved(with: [window(1)], during: { isThere = holdTheLock() }).get().status == 0)
        #expect(await isThere.value)
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @MainActor @Test func newerPositionsAreKept() throws {
        defer { [path, lockPath].forEach { unlink($0) } }
        let saved = SavedPositions(path: path)
        try saved.save([window(1)])
        #expect(try compareSaved(with: [window(1)], during: { try? saved.save([window(1, x: 5)]) }).get().status == 0)
        #expect(try compareSaved(with: [window(1, x: 5)]).get().status == 0)
        #expect(compareSaved(with: []) == .failure(.nothingSaved))
    }
}
