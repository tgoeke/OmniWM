import CoreGraphics
import Testing

@testable import TestAppCore

@Suite struct OptionsTests {
    @Test func defaults() throws {
        let options = try Options(kind: .windows, arguments: [], longestRun: 4200)
        #expect(options.state == .normal)
        #expect(options.title == nil)
        #expect(options.closeAfterSeconds == 70 * 60)
    }

    @Test func readsEveryWindowsOption() throws {
        let options = try Options(
            kind: .windows,
            arguments: ["--frame", "-390,20,400,300", "--state", "hidden", "--title", "marker", "--close-after", "9"],
            longestRun: 4200)
        #expect(options.frame == CGRect(x: -390, y: 20, width: 400, height: 300))
        #expect(options.state == .hidden)
        #expect(options.title == "marker")
        #expect(options.closeAfterSeconds == 9)
    }

    /// Criterion 1 of story S1.09.
    @Test(arguments: [1, 50, 100]) func opensSeveralWindowsAtDifferentPlaces(count: Int) throws {
        let options = try Options(
            kind: .windows, arguments: ["--count", "\(count)", "--frame", "-500,40,300,200"], longestRun: 4200)
        #expect(options.frames.count == count && options.frames[0] == options.frame)
        #expect(Set(options.frames.map { "\($0.origin)" }).count == count)
        #expect(options.frames.allSatisfy { $0.size == options.frame.size })
        // Close enough together for any display.
        #expect(options.frames.allSatisfy { CGRect(x: -500, y: 40, width: 600, height: 500).contains($0) })
    }

    @Test func withoutACountThereIsOneWindow() throws {
        let options = try Options(kind: .windows, arguments: [], longestRun: 4200)
        #expect(options.frames == [options.frame])
    }

    @Test(arguments: WindowState.allCases) func readsEveryState(state: WindowState) throws {
        #expect(try Options(kind: .windows, arguments: ["--state", state.rawValue], longestRun: 4200).state == state)
    }

    @Test(arguments: [1, 60]) func acceptsFreezeLimits(seconds: Int) throws {
        #expect(try Options(kind: .frozen, arguments: ["--freeze", "\(seconds)"], longestRun: 4200).freezeSeconds == seconds)
    }

    @Test(arguments: [
        ["--no-such-option"], ["stray"], ["--frame"], ["--frame", "1,2,300"], ["--frame", "1,2,300,200,5"],
        ["--frame", "1,2,300,x"], ["--frame", "1,2,300,"], ["--frame", "0,0,199,300"], ["--frame", "0,0,300,99"],
        ["--frame", "100001,0,300,300"], ["--state", "sideways"], ["--title", ""], ["--freeze", "5"],
        ["--title", String(repeating: "x", count: 201)], ["--close-after", "0"], ["--close-after", "4201"],
        ["--close-after", "1.5"], ["--state", "hidden", "--state", "normal"],
        ["--count"], ["--count", "0"], ["--count", "101"], ["--count", "2.5"], ["--count", "2", "--count", "3"],
        ["--count", "2", "--state", "minimized"], ["--state", "fullscreen", "--count", "2"],
    ])
    func refusesForWindows(arguments: [String]) {
        #expect(throws: OptionError.self) { try Options(kind: .windows, arguments: arguments, longestRun: 4200) }
    }

    @Test(arguments: [[], ["--freeze"], ["--freeze", "0"], ["--freeze", "61"], ["--freeze", "-1"], ["--freeze", "soon"]])
    func refusesForFrozen(arguments: [String]) {
        #expect(throws: OptionError.self) { try Options(kind: .frozen, arguments: arguments, longestRun: 4200) }
    }

    @Test(arguments: [TestAppKind.fighter, .reopener, .frozen]) func onlyWindowsHasTitleAndState(kind: TestAppKind) {
        #expect(throws: OptionError(description: "unknown option --title")) {
            try Options(kind: kind, arguments: ["--title", "x"], longestRun: 4200)
        }
        #expect(throws: OptionError(description: "unknown option --count")) {
            try Options(kind: kind, arguments: ["--count", "2"], longestRun: 4200)
        }
        #expect(throws: OptionError(description: "unknown option --state")) {
            try Options(kind: kind, arguments: ["--state", "hidden"], longestRun: 4200)
        }
    }

    @Test func applicationsHaveTheirOwnNamesAndIDs() {
        #expect(Set(TestAppKind.allCases.map(\.name)).count == 4)
        #expect(Set(TestAppKind.allCases.map(\.bundleID)).count == 4)
        for kind in TestAppKind.allCases { #expect(TestAppKind(bundleID: kind.bundleID) == kind) }
        #expect(TestAppKind(bundleID: "com.example.other") == nil)
    }
}
