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

    @Test func thingsThatAreNotReallyWindowsDoNotCount() {
        let before = [window(1, alpha: 0), window(2, width: 40), window(3, onScreen: false)]
        #expect(compare(before, [window(1, x: 5, alpha: 0), window(2, x: 5, width: 40)]).lines.count == 1)
    }

    @Test func savedPositionsArePrivateAndDeleted() throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "omnipark-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let saved = SavedPositions(path: path)
        let windows = [window(1, x: 0.1), window(2, isTest: true)]
        #expect(try saved.take() == nil)
        try saved.save([])
        try saved.save(windows)
        let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(try saved.take() == windows)
        #expect(!FileManager.default.fileExists(atPath: path))

        try Data("damaged".utf8).write(to: URL(filePath: path))
        #expect(throws: (any Error).self) { try saved.take() }
        #expect(!FileManager.default.fileExists(atPath: path))
    }
}
