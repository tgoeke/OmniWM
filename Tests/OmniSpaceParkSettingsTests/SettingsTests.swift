import Foundation
import Testing

@testable import OmniSpaceParkSettings

/// The numbers are those of the acceptance criteria in story S1.08. Every file is in a temporary folder.
@Suite final class SettingsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "ospark-\(UUID())")
    private var path: String { folder.path + "/ospark.json" }

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func file(_ text: String) throws -> SettingsFile {
        try Data(text.utf8).write(to: URL(filePath: path))
        return SettingsFile(path: path)
    }

    private func mistakes(_ text: String) -> [String] {
        do throws(Settings.Mistakes) { _ = try Settings(json: Data(text.utf8)) } catch { return error.lines }
        return []
    }

    // MARK: 2

    /// The times of commit 235b982, before they became settings.
    @Test func c2_theDefaultsAreTheTimesFromBefore() {
        let before: [Setting: Double] = [
            .parkingTimeHidden: 20, .parkingSteadyAfterSleep: 5, .parkingDisplayMissingAfterSleep: 15,
            .parkingLongestWaitAfterSleep: 120, .parkingDisplayAppears: 10, .parkingDisplayDisappears: 15,
            .parkingDisplaysSettle: 1, .parkingDisplaysGoBack: 5, .parkingWindowArrives: 1, .parkingWindowsReturn: 10,
            // Added later.
            .parkingWindowsMoveLate: 6, .parkingRequest: 5, .parkingLog: 0.5, .rescueLog: 0.2, .parkingSelfMoves: 5,
            .parkingFightTime: 10, .parkingFightMoves: 10, .parkingTestAppOpens: 10, .parkingTestAppQuits: 5,
            .parkingTestAppCloses: 2, .parkingTestAppRests: 1, .parkingTestAppLastOutput: 0.2,
            .parkingOwnWindowsAppear: 0.5, .parkingPauseBetweenLooks: 0.05, .parkingPauseBetweenTrialLooks: 0.02,
            .parkingPauseBetweenReturns: 0.2, .parkingPauseBeforeLastLook: 0.4,
            .rescueRequest: 1, .rescueReading: 4, .rescueMoving: 7.5, .rescueWhole: 8,
            .rescuePauseBeforeLastLook: 0.4, .rescueLastWindowList: 0.5, .rescueMacOSDoesNotAnswer: 9.5,
            .checkRescueTime: 10, .checkTimeFrozen: 45, .checkTestWindowOpens: 10, .checkWindowComesIntoView: 1,
            .checkWindowLeavesView: 3, .checkWindowCloses: 2, .checkFullscreenCloses: 1.5, .checkProgramEnds: 2,
            .checkLastOutput: 1, .checkStopEnds: 10, .checkPauseAfterRescue: 0.5, .checkPauseBetweenLooks: 0.05,
            .checkPauseBetweenWindowLists: 0.1,
            // Added with story S1.09.
            .checkManyWindowsOpen: 60, .checkManyWindowsMove: 10, .checkParktestTime: 600, .checkParktestStops: 300,
            .checkMemoryAnswer: 2,
            .testAppsPauseBetweenLooks: 0.1, .testAppsEqualLooks: 5, .testAppsMostLooks: 20, .testAppsStateChanges: 5,
            .testAppsPauseBeforeFightingBack: 0.15, .testAppsPauseBeforeFreezing: 0.5, .testAppsPauseWhileFrozen: 0.02,
            .testAppsPauseBetweenParentChecks: 0.25, .testAppsLongestRun: 4200,
        ]
        #expect(before.count == Setting.allCases.count)
        for setting in Setting.allCases { #expect(Settings()[setting] == before[setting], "\(setting.rawValue)") }
        #expect(Settings().time(.parkingPauseBetweenTrialLooks) == .milliseconds(20))
        #expect(Settings().time(.rescueMoving) == .milliseconds(7500))
    }

    @Test func c2_noFileMeansDefaultsAndNoneIsCreated() throws {
        for path in [path, folder.path + "/none/settings.json"] {
            let file = SettingsFile(path: path)
            #expect(file.settings == Settings() && file.problem == nil)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [])
    }

    // MARK: 3

    @Test func c3_oneChangeKeepsTheOtherDefaults() throws {
        let file = try file(#"{ "parking.displayMissingAfterSleep": 30 }"#)
        #expect(file.problem == nil)
        #expect(file.settings.time(.parkingDisplayMissingAfterSleep) == .seconds(30))
        for setting in Setting.allCases where setting != .parkingDisplayMissingAfterSleep {
            #expect(file.settings[setting] == setting.definition.standard)
        }
    }

    @Test func c3_readsDecimalsAndEveryWayToWriteANumber() throws {
        let file = try file(#"{"parking.timeHidden":2.5e0, "rescue.request" : 0.75, "parking.fightMoves": 3.0}"#)
        #expect(file.settings.time(.parkingTimeHidden) == .milliseconds(2500))
        #expect(file.settings.time(.rescueRequest) == .milliseconds(750))
        #expect(file.settings.count(.parkingFightMoves) == 3)
        #expect(mistakes("{}") == [] && mistakes("\u{FEFF}{}") == [])
    }

    @Test func c3_followsALinkToAFile() throws {
        _ = try file(#"{ "parking.timeHidden": 7 }"#)
        let link = folder.path + "/link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: path)
        #expect(SettingsFile(path: link).settings[.parkingTimeHidden] == 7)
    }

    /// A program that a tool started does not look at the file, whatever that holds now.
    @Test(arguments: ["{}", #"{ "parking.timeHidden": 2.7, "testApps.mostLooks": 30, "rescue.request": 0.1 }"#])
    func c3_settingsArePassedOn(_ json: String) throws {
        let settings = try Settings(json: Data(json.utf8))
        for text in [#"{ "parking.timeHidden": 7 }"#, "no"] {
            let path = try file(text).path
            let passed = SettingsFile.fromStarter(environment: settings.environment, path: path)
            #expect(passed.settings == settings && passed.problem == nil)
        }
        #expect(settings.environment["PATH"] == ProcessInfo.processInfo.environment["PATH"])
    }

    @Test(arguments: [[:], ["OSPARK_SETTINGS": ""], ["OSPARK_SETTINGS": #"{ "parking.timeHidden": 0 }"#]])
    func c3_withoutPassedSettingsTheFileCounts(_ environment: [String: String]) throws {
        let path = try file(#"{ "parking.timeHidden": 7 }"#).path
        #expect(SettingsFile.fromStarter(environment: environment, path: path).settings[.parkingTimeHidden] == 7)
    }

    // MARK: The folders

    @Test func theToolsHaveTheirOwnNamesInTheSharedFolders() {
        let home = URL.homeDirectory.path
        #expect(Folders.settingsFile == home + "/.config/omnispacewm/ospark.json" && SettingsFile().path == Folders.settingsFile)
        #expect(Folders.logs == home + "/Library/Logs/omnispacewm/ospark")
        #expect(Folders.savedPositions == home + "/Library/Application Support/omnispacewm/ospark")
    }

    /// Those of the app are beside it. Neither a mistake in them nor the lack of the file matters.
    @Test func readsNoFileBesideIt() throws {
        for name in ["settings.json", "settings.luau", "ospark.json~"] {
            try Data(#"{ "parking.timeHidden": 0 }"#.utf8).write(to: folder.appending(path: name))
        }
        #expect(SettingsFile(path: path).problem == nil && SettingsFile(path: path).settings == Settings())
        try Data(#"{ "parking.timeHidden": 7 }"#.utf8).write(to: URL(filePath: path))
        #expect(SettingsFile(path: path).problem == nil && SettingsFile(path: path).settings[.parkingTimeHidden] == 7)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 4)
    }

    // MARK: 5

    @Test func c5_listsEverySettingAndMarksTheChangedOnes() throws {
        let before = Data(#"{ "parking.timeHidden": 5, "rescue.request": 1 }"#.utf8)
        let file = try file(String(decoding: before, as: UTF8.self))
        let text = file.list.joined(separator: "\n")
        #expect(text.contains("Settings file: \(path)"))
        #expect(file.list.contains("* parking.timeHidden: 5 s (changed, default 20 s, accepts 1 to 3600 s)"))
        // A default that is written out is not a change.
        #expect(file.list.contains("  rescue.request: 1 s (default 1 s, accepts 0.1 to 5 s)"))
        #expect(file.list.contains("  parking.fightMoves: 10 (default 10, accepts 1 to 100, whole numbers only)"))
        #expect(file.list.contains("  check.timeFrozen: 45 s (default 45 s, accepts 6 to 60 s, whole numbers only)"))
        #expect(file.list.count { $0.hasPrefix("*") } == 1)
        for setting in Setting.allCases {
            #expect(file.list.contains { $0.dropFirst(2).hasPrefix("\(setting.rawValue): ") })
            #expect(text.contains(setting.definition.purpose))
        }
        #expect(try Data(contentsOf: URL(filePath: path)) == before)
    }

    @Test func c5_listsTheDefaultsInAnyStateOfTheFile() throws {
        let missing = SettingsFile(path: path).list
        #expect(missing.contains("It does not exist, so every setting has its default."))
        let bad = try file(#"{ "parking.timeHidden": 5, "nonsense": 1 }"#).list
        #expect(bad[0].contains("\"nonsense\" is not a setting"))
        #expect(bad.contains { $0.contains("These are the defaults.") })
        #expect(missing.suffix(Setting.allCases.count * 2) == bad.suffix(Setting.allCases.count * 2))
    }

    // MARK: 6

    @Test(arguments: [
        #""soon""#, #""30""#, "true", "false", "null", "[30]", "{}", "0", "-5", "0.5", "3600.1", "1e30",
    ])
    func c6_refusesAValueThatIsNoTime(_ value: String) {
        let lines = mistakes("{ \"parking.timeHidden\": \(value) }")
        #expect(lines.count == 1)
        #expect(lines.first?.hasPrefix("parking.timeHidden must be a number of seconds from 1 to 3600") == true, "\(lines)")
    }

    @Test(arguments: ["1e999", "-1e999", "NaN", "Infinity", "0x10", "01", "+5"])
    func c6_refusesANumberThatIsNotFinite(_ value: String) {
        #expect(mistakes("{ \"parking.timeHidden\": \(value) }").count == 1)
    }

    @Test func c6_wholeNumbers() {
        #expect(mistakes(#"{ "parking.selfMoves": 1 }"#).count == 1 && mistakes(#"{ "parking.selfMoves": 2 }"#) == [])
        #expect(mistakes(#"{ "parking.fightMoves": 2.5 }"#) == ["parking.fightMoves must be a whole number from 1 to 100, not 2.5"])
        #expect(mistakes(#"{ "check.timeFrozen": 45.5 }"#).count == 1)
    }

    @Test func c6_acceptsTheEndsOfEveryRangeAndNothingBeyond() {
        for setting in Setting.allCases {
            let range = setting.definition.range
            #expect(range.contains(setting.definition.standard) && setting.accepts(setting.definition.standard))
            #expect(setting.accepts(range.lowerBound) && setting.accepts(range.upperBound))
            #expect(!setting.accepts(range.lowerBound.nextDown) && !setting.accepts(range.upperBound.nextUp))
            #expect(!setting.accepts(.nan) && !setting.accepts(.infinity))
            // No wait of nothing, and none without an end.
            #expect(range.lowerBound > 0 && range.upperBound <= 86_400)
        }
    }

    @Test func c6_namesEveryMistake() throws {
        let file = try file(
            #"{ "parking.fightTime": 0, "parking.nonsense": 1, "rescue.whole": "8", "parking.timeHidden": 5 }"#)
        let problem = try #require(file.problem)
        #expect(problem.contains(path))
        #expect(problem.contains("- parking.fightTime must be a number of seconds from 1 to 300, not 0"))
        #expect(problem.contains("- \"parking.nonsense\" is not a setting."))
        #expect(problem.contains("- rescue.whole must be a number of seconds from 1.5 to 25, without quotation marks"))
        #expect(problem.split(separator: "\n").count == 4)
        // Not even the right value is used.
        #expect(file.settings == Settings())
    }

    @Test func c6_refusesANameThatIsGivenTwice() {
        for text in [
            #"{ "parking.timeHidden": 5, "parking.timeHidden": 5 }"#,
            #"{ "parking.timeHidden": 5, "parking\u002etimeHidden": 6 }"#,
        ] {
            #expect(mistakes(text) == ["\"parking.timeHidden\" must be given only once"])
        }
        // Names inside a value are not settings.
        #expect(mistakes(#"{ "rescue.request": { "a": 1, "a": 2 } }"#).count == 1)
        #expect(mistakes(#"{ "a\"b:{": 1, "caf\u00e9": 1, "cafe\u0301": 1 }"#).count == 3)
    }

    @Test(arguments: ["", " ", "{", "{ \"parking.timeHidden\" 5 }", "[]", "5", "\"text\"", "{ 5: 5 }", "{} {}", "// no\n{}"])
    func c6_refusesATextThatIsNoSettings(_ text: String) throws {
        let file = try file(text)
        #expect(file.problem?.contains("Example: { \"parking.displayMissingAfterSleep\": 30 }") == true)
        #expect(file.settings == Settings())
    }

    /// Whatever the file holds, reading it ends with settings or with mistakes.
    @Test func c6_noDamageEndsTheProgram() throws {
        let text = Array(#"{ "parking.timeHidden": 5, "a\"\\\u00e9": [1, {"b": "c"}], "rescue.request": 2 }"#.utf8)
        for length in 0...text.count { _ = try? Settings(json: Data(text.prefix(length))) }
        for index in text.indices {
            for byte: UInt8 in [0, 34, 58, 92, 123, 125, 255] {
                var damaged = text
                damaged[index] = byte
                _ = try? Settings(json: Data(damaged))
            }
        }
        #expect(throws: Settings.Mistakes.self) { try Settings(json: Data(repeating: 91, count: 90_000)) }
        #expect(throws: Settings.Mistakes.self) { try Settings(json: "{}".data(using: .utf16LittleEndian)!) }
    }

    /// Each pair of values is accepted alone, but not together.
    @Test(arguments: [
        (#"{ "parking.steadyAfterSleep": 16 }"#, "parking.displayMissingAfterSleep"),
        (#"{ "parking.displayMissingAfterSleep": 121 }"#, "parking.longestWaitAfterSleep"),
        (#"{ "parking.displayMissingAfterSleep": 120 }"#, "parking.longestWaitAfterSleep"),
        (#"{ "parking.steadyAfterSleep": 10, "parking.displayMissingAfterSleep": 10, "parking.longestWaitAfterSleep": 10 }"#, "parking.longestWaitAfterSleep"),
        (#"{ "parking.displaysSettle": 2.6 }"#, "parking.displaysGoBack"),
        (#"{ "rescue.lastWindowList": 3.2 }"#, "rescue.moving"),
        (#"{ "parking.displaysSettle": 9, "parking.displaysGoBack": 20, "parking.displayAppears": 9 }"#, "parking.displayAppears"),
        (#"{ "parking.windowArrives": 10, "parking.fightTime": 20 }"#, "parking.windowsReturn"),
        (#"{ "parking.fightTime": 1 }"#, "parking.fightTime"),
        (#"{ "parking.pauseBetweenTrialLooks": 0.15 }"#, "testApps.pauseBeforeFightingBack"),
        (#"{ "testApps.mostLooks": 100, "check.testWindowOpens": 30 }"#, "parking.testAppOpens"),
        (#"{ "testApps.equalLooks": 21 }"#, "testApps.mostLooks"),
        (#"{ "testApps.stateChanges": 8 }"#, "check.testWindowOpens"),
        (#"{ "testApps.pauseBeforeFreezing": 8 }"#, "check.testWindowOpens"),
        (#"{ "rescue.request": 4 }"#, "rescue.reading"),
        (#"{ "rescue.reading": 6.1 }"#, "rescue.moving"),
        (#"{ "rescue.moving": 8 }"#, "rescue.whole"),
        (#"{ "rescue.whole": 9 }"#, "rescue.macOSDoesNotAnswer"),
        (#"{ "rescue.macOSDoesNotAnswer": 10 }"#, "check.rescueTime"),
        (#"{ "check.timeFrozen": 22 }"#, "check.timeFrozen"),
        (#"{ "check.programEnds": 5, "check.stopEnds": 5 }"#, "check.stopEnds"),
    ])
    func c6_refusesTimesThatContradictEachOther(_ text: String, _ limit: String) {
        let lines = mistakes(text)
        #expect(lines.contains { $0.contains("than \(limit), which is") || $0.contains("at most \(limit), which is") }, "\(lines)")
    }

    @Test func c6_saysHowTimesContradict() {
        #expect(mistakes(#"{ "rescue.reading": 6.3 }"#) == [
            "rescue.reading + rescue.request + rescue.pauseBeforeLastLook is 7.7 s, but must be less than rescue.moving, "
                + "which is 7.5 s"
        ])
        #expect(mistakes(#"{ "testApps.equalLooks": 21 }"#) == [
            "testApps.equalLooks is 21, but must be at most testApps.mostLooks, which is 20"
        ])
        #expect(mistakes(#"{ "parking.steadyAfterSleep": 15 }"#) == [])
        // Only one of the two times after sleep is waited for, and no test window changes its state and freezes.
        #expect(mistakes(#"{ "parking.longestWaitAfterSleep": 20 }"#) == [])
        #expect(mistakes(#"{ "testApps.pauseBeforeFreezing": 3.5 }"#) == [])
        // One wrong value is one mistake.
        #expect(mistakes(#"{ "rescue.reading": 700 }"#).count == 1)
    }

    /// A longer rescue is possible, up to the end of the range.
    @Test func c6_slowerTimesFitTogether() {
        #expect(mistakes("""
            { "rescue.request": 5, "rescue.reading": 18, "rescue.moving": 24, "rescue.whole": 25,
              "rescue.macOSDoesNotAnswer": 27, "check.rescueTime": 28, "check.timeFrozen": 60 }
            """) == [])
        #expect(mistakes("""
            { "parking.steadyAfterSleep": 60, "parking.displayMissingAfterSleep": 300,
              "parking.longestWaitAfterSleep": 1800 }
            """) == [])
    }

    @Test func c6_theDefaultsFollowEveryRule() {
        #expect(Rule.all.allSatisfy { $0.mistake(in: Settings()) == nil })
    }

    /// Windows can be hidden for an hour, and no test application may close before.
    @Test func c6_theLongestHoldIsShorterThanATestApplicationRuns() {
        #expect(Duration.minutes(60).inSeconds == Setting.parkingTimeHidden.definition.range.upperBound)
        #expect(Setting.parkingTimeHidden.definition.range.upperBound < Setting.testAppsLongestRun.definition.range.lowerBound)
    }

    // MARK: 6 and 7, a file that cannot be read

    @Test(.timeLimit(.minutes(1))) func c6_neverWaitsForTheFile() throws {
        #expect(mkfifo(path, 0o600) == 0)
        let link = folder.path + "/link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: folder.path + "/nowhere")
        let time = ContinuousClock().measure {
            for path in [path, folder.path, "/dev/zero", "/dev/tty", link, path + "/below"] {
                let file = SettingsFile(path: path)
                #expect(file.problem != nil && file.settings == Settings(), "\(path)")
            }
        }
        #expect(time < .seconds(5))
    }

    @Test func c6_aMissingRelativePathIsNoMistake() {
        for path in ["missing-\(UUID()).json", "missing-\(UUID())/ospark.json", "../missing-\(UUID()).json", ""] {
            #expect(!Folders.isBehindBrokenLink(path))
        }
        #expect(SettingsFile(path: "missing-\(UUID()).json").problem == nil)
    }

    /// The file can be on a disk that is not there now, so the defaults would be a guess.
    @Test func c6_aFolderBehindABrokenLinkIsAMistake() throws {
        let (link, disk) = (folder.path + "/link", folder.path + "/disk")
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: disk)
        for path in [link + "/ospark.json", link + "/omnispacewm/ospark.json"] {
            let file = SettingsFile(path: path)
            #expect(file.problem?.contains("a link to its folder leads to nothing") == true && file.settings == Settings())
        }
        // With the disk, there is just no file.
        try FileManager.default.createDirectory(atPath: disk, withIntermediateDirectories: false)
        for path in [link + "/ospark.json", link + "/omnispacewm/ospark.json"] { #expect(SettingsFile(path: path).problem == nil) }
    }

    @Test func c6_refusesAHugeFileAndALockedOne() throws {
        #expect(FileManager.default.createFile(atPath: path, contents: nil))
        // No disk space is used.
        #expect(truncate(path, 1 << 40) == 0)
        #expect(SettingsFile(path: path).problem?.contains("larger than 100000 bytes") == true)
        _ = try file("{}")
        #expect(chmod(path, 0) == 0)
        #expect(SettingsFile(path: path).problem?.contains("Permission denied") == true)
    }

    /// `ospark-check` reads indented lines of `gather-windows` as results.
    @Test func c6_everyMistakeIsOneLineWithoutIndent() throws {
        let problem = try #require(try file(#"{ "  Mail has 1 window\n did not answer": 1, "rescue.whole": 0 }"#).problem)
        for line in problem.split(separator: "\n").dropFirst() { #expect(line.hasPrefix("- ")) }
        #expect(problem.split(separator: "\n").count == 3)
    }

    // MARK: 8

    @Test func c8_namesTheChangedSettingsThatAToolUses() throws {
        let settings = try file(
            #"{ "parking.timeHidden": 5, "parking.request": 3, "rescue.request": 0.5, "check.stopEnds": 9, "testApps.pauseBeforeFightingBack": 0.2 }"#
        ).settings
        #expect(settings.changes(for: .parktest) == [
            "Changed settings:", "  parking.timeHidden: 5 s, default 20 s", "  parking.request: 3 s, default 5 s",
            "  testApps.pauseBeforeFightingBack: 0.2 s, default 0.15 s",
        ])
        #expect(settings.changes(for: .check) == [
            "Changed settings:", "  rescue.request: 0.5 s, default 1 s", "  check.stopEnds: 9 s, default 10 s",
        ])
        #expect(Settings().changes(for: .parktest) == [])
        #expect(settings.changes(for: .many) == [
            "Changed settings:", "  parking.timeHidden: 5 s, default 20 s", "  parking.request: 3 s, default 5 s",
            "  rescue.request: 0.5 s, default 1 s", "  check.stopEnds: 9 s, default 10 s",
        ])
        for setting in Setting.allCases {
            #expect([Settings.Tool.parktest, .check, .many].contains { setting.isUsed(by: $0) }, "\(setting.rawValue)")
        }
        #expect(!Setting.checkParktestTime.isUsed(by: .check))
    }

    @Test func timesAreReadable() {
        let texts = [0.5, 1, 5, 59, 60, 61, 90, 120, 3600].map { Duration(inSeconds: $0).plainText }
        #expect(texts == [
            "0.5 seconds", "1 second", "5 seconds", "59 seconds", "1 minute", "61 seconds", "90 seconds", "2 minutes",
            "60 minutes",
        ])
    }
}
