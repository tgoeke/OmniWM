import Foundation
import Testing

@testable import OmniSpaceParkSettings

/// Reads the source files and the documents of this repository.
@Suite struct SourceTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    private struct Source {
        let name: String
        let text: String
    }

    private func sources() throws -> [Source] {
        let folder = Self.root.appending(path: "Sources")
        let paths = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
            .filter { path in [".swift", ".m", ".h", ".c"].contains { path.hasSuffix($0) } }
        try #require(paths.count > 30)
        return try paths.sorted().map {
            Source(name: $0, text: try String(contentsOf: folder.appending(path: $0), encoding: .utf8))
        }
    }

    // MARK: 1

    /// If this fails, add the time to `Setting` instead of allowing it here.
    /// A number that is no time needs a name that says so. See `otherNumbers`.
    @Test func c1_noWaitInTheSourcesIsFixed() throws {
        var found: [String] = []
        for source in try sources() {
            if source.name == "OmniSpaceParkSettings/Times.swift" {
                // It changes units, so it must have numbers.
                #expect(!FixedWaits.waits(source.text))
            } else {
                found += FixedWaits.find(in: source.text).map { "\(source.name): \($0)" }
            }
        }
        // A measurement. Nothing waits for it.
        let tolerance = "OmniSpaceParkCore/WindowReturn.swift: static let clockTolerance = Duration.milliseconds(500)"
        #expect(found == [tolerance])
    }

    @Test func c1_everySettingIsUsed() throws {
        let code = try sources().filter { !$0.name.hasPrefix("OmniSpaceParkSettings/") }.map(\.text).joined(separator: "\n")
        for setting in Setting.allCases {
            #expect(code.contains(try Regex("\\.\(setting)\\b")), "\(setting.rawValue)")
        }
    }

    /// Otherwise a program could use the defaults and forget the file.
    @Test func c1_noProgramMakesItsOwnSettings() throws {
        for source in try sources() where !source.name.hasPrefix("OmniSpaceParkSettings/") {
            #expect(!FixedWaits.makesSettings(source.text), "\(source.name)")
        }
    }

    @Test func c1_findsOwnSettings() {
        for code in [
            "Limits(Settings())", "let s = Settings.init()", "init(settings: Settings = .init()) {}", "Limits(.init())",
            "ParkingLimits( .init())", "try Settings(json: data)", "Setting.rescueRequest.definition.standard",
        ] { #expect(FixedWaits.makesSettings(code), "\(code)") }
        for code in ["RunningParkingMac(stop: stop, settings: file.settings)", "SettingsFile()", "// Settings()", "super.init()"] {
            #expect(!FixedWaits.makesSettings(code), "\(code)")
        }
    }

    @Test(arguments: [
        "sleep(10)", "usleep(250_000)", "Thread.sleep(forTimeInterval: 0.5)", "try? await Task.sleep(for: .seconds(1))",
        "try await Task.sleep(nanoseconds: 5_000)", "mac.wait(.milliseconds(200))", "desk.wait(0.5)", "wait(isInView ? 1 : 3) { done }",
        "group.wait(timeout: .now() + 1)", "queue.asyncAfter(deadline: .now() + 0.2) { go() }", "child.waitForEnd(2)",
        "RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))", "AXUIElementSetMessagingTimeout(element, 1.5)",
        "Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in }", "poll(&files, 1, 500)",
        "let end = ContinuousClock.now + .seconds(5)", "let end = clock.now.advanced(by: .milliseconds(20))",
        "static let timeLimit = 10.0", "private static let secondsFrozen = 45", "let longestRun = 70 * 60",
        "var quiet: Duration = .seconds(1)", "let x: TimeInterval = 4", "func go(timeout: Double = 5) {}",
        "Mover(mac: mac, settle: .milliseconds(\n  400))", "Duration(inSeconds: 0.5)", "open(limit: 7)",
        "for _ in 0..<20 {\n  guard isOpen else { return }\n  desk.wait(pause)\n}",
        "for _ in 1...50 where !isDone { try? await Task.sleep(for: pause) }",
        "say(\"a \\(name ?? \"b\") // c\"); sleep(3)", "dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5), queue, block);",
        // A number with a name that does not say what it is.
        "let grace = 3.0; mac.wait(Duration(inSeconds: grace))", "static let quiet = 0.3", "static let settle = 2.5",
        "var tries = 20", "let lag = isSlow ? 3 : limits.lag", "let (first, second) = (3.0, 0.5)", "let steps = [0.1, 0.5]",
        "var quiet: Double { 0.3 }", "func grace() -> Double {\n  return 3\n}", "func look(tries: Int = 20) {}", "quiet = 0.3",
        // A fixed number of looks.
        "while tries < 20, !isOpen { mac.wait(limits.pause); tries += 1 }",
        "while true { tries += 1; if tries > 20 { break }; mac.wait(limits.pause) }",
        "repeat { mac.wait(limits.pause); tries += 1 } while tries < 20",
        "for _ in (0..<20) { mac.wait(limits.pause) }", "for _ in 0...20 { mac.wait(limits.pause) }",
        "for _ in stride(from: 0, to: 20, by: 1) { mac.wait(limits.pause) }", "for _ in [1, 2, 3] { mac.wait(limits.pause) }",
        "(0..<20).forEach { _ in mac.wait(limits.pause) }", "_ = (0..<20)\n  .first { _ in mac.wait(limits.pause); return isOpen }",
        "stride(from: 0, to: 20, by: 1).forEach { _ in mac.wait(limits.pause) }",
        "for look in looks {\n  guard look < 20 else { break }\n  mac.wait(limits.pause)\n}",
        // A fixed moment.
        "let end = Date().addingTimeInterval(5)", "let end = Date() + 5", "let end = DispatchTime.now() + 5",
        "let end = clock.now + 5", "let end = mac.awake + TimeInterval(5)", "if Date().timeIntervalSince(start) > 5 { return }",
        "while elapsed < 5 { look() }", "CFRunLoopRunInMode(.defaultMode, 0.5, false)", "pause(3)",
        // Inside a text.
        #"let message = "result \(group.wait(timeout: .now() + 2))""#, #"say("a \(name ?? "b \(wait(3))") c")"#,
        ##"say(#"x \#(group.wait(timeout: .now() + 2))"#)"##, ###"say(##"a "# \#(b) \##(wait(3))"##)"###,
        "say(#\"\"\"\n  a \"b\" \\#(wait(3))\n  \"\"\"#)", ##"say(#"a\"#); sleep(3)"##, ##"say(#""""#); sleep(3)"##,
        #"let message = "result \(/* 2) join worker */ group.wait(timeout: .now() + 2))""#,
        // Objective-C.
        "[NSThread sleepForTimeInterval:0.5];", "[NSThread sleepForTimeInterval: .5];", "[NSThread sleepForTimeInterval:\n  0.5];", "[self performSelector:@selector(go) withObject:nil afterDelay: 2];",
        "[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];",
        // A list with a type.
        "let backoff: [TimeInterval] = [0.25, 0.5]\nfor delay in backoff { Thread.sleep(forTimeInterval: delay) }",
        "let backoff: Array<Double> = [0.25]", "let steps: [String: Double]? = [name: 0.5]", "let steps = [0, 0.5]",
        "let backoff: [String: TimeInterval] = [\"busy\": 0.25, \"retry\": 0.5]", "let steps = [\"busy\": 0.25]",
        "backoff[\"busy\"] = 0.25", "steps[0] = 0.5",
    ])
    func c1_findsAFixedWait(_ code: String) {
        #expect(FixedWaits.find(in: "let a = b\n" + code).count == 1, "\(code)")
    }

    @Test(arguments: [
        "mac.wait(limits.pause)", "sleep(settings.time(.checkStopEnds))", "waitForEnd(.zero)", "group.wait(timeout: .now() + max(0, rest))",
        "let time = duration / .seconds(1)", "// sleep(10)", "/* wait(5) */", "say(\"wait(5) for 10 seconds, limit: 4\")",
        "say(\"\"\"\n  sleep(3)\n  \"\"\")", #"say("sleep(3) \(name) wait(5) \(count + 1)")"#, ##"say(#"sleep(3) \(wait(5)) "wait(5)" \#(name)"#)"##,
        "for index in 0..<20 { total += index }", "for _ in 0..<count { wait(pause) }",
        "wait(for: number, limits: limits) { $0.distance(from: target) <= 1 }", "let size = CGSize(width: 480, height: 320)",
        "if elapsed >= limit, count == 2 { return }", "let mostBytes = 100_000", "wait(within: limit, until: { looks > 3 })",
        "for _ in 0..<settings.count(.testAppsMostLooks) { wait(pause) }", "while !isDone { wait(pause); if count > 0 { return } }",
        "while true { wait(limits.pause) }", "while pid > 1 { pid = parent(of: pid) }", "let first = pair.1", "count += 1",
        "case rescue = 1, nothingElse", "static let offset: CGFloat = 30", "let isOpen = count == 2", "let last = parts[3]",
        "for window in windows { wait(pause) }\nlet size = 5", "if (1...60).contains(minutes) { hold = minutes }",
    ])
    func c1_acceptsOtherCode(_ code: String) {
        #expect(FixedWaits.find(in: code) == [], "\(code)")
    }

    /// So that the folders of the tools cannot drift apart.
    @Test func onlyOneFileNamesTheFolders() throws {
        let names = ["homeDirectory", "libraryDirectory", "applicationSupportDirectory", "/ospark\"", "/omnispacewm", "Application Support"]
        for source in try sources() {
            let found = names.filter { source.text.contains($0) }
            #expect(source.name == "OmniSpaceParkSettings/Folders.swift" ? found.count >= 3 : found == [], "\(source.name): \(found)")
        }
    }

    // MARK: The logs

    /// The logs of story S1.10 depend on these lines, and no test can run them, because they reach real windows.
    @Test func bothProgramsUseTheLoggedMac() throws {
        func program(_ name: String) throws -> String {
            let source = try #require(try sources().first { $0.name == name + "/main.swift" })
            return FixedWaits.withoutCommentsAndTexts(source.text)
        }
        let rescue = try program("gather-windows")
        #expect(rescue.contains("let logged = log.map { LoggedMac(mac, log: $0,"))
        #expect(rescue.matches(of: /\bon: ([^)]*)/).map(\.output.1) == ["logged ?? mac"])
        #expect(rescue.contains("let interruptions = log.map { logInterruptions(in: $0) }"))
        let parking = try program("parktest")
        #expect(parking.contains("let mac: any ParkingMac = log.map { LoggedParkingMac(running, log: $0) } ?? running"))
        let macs = parking.matches(of: /\bon: (\w+)/).map(\.output.1)
        #expect(macs.count == 3 && Set(macs) == ["mac"])
        // After an interruption, `end` lets the signal end the program.
        #expect(rescue.matches(of: /log\?\.end\(/).count == 2 && parking.matches(of: /log\?\.end\(/).count == 1)
        for program in [rescue, parking] { #expect(!program.contains("log?.finish(")) }
        #expect(parking.contains(/withExtendedLifetime\(log\.map \{ logInterruptions\(in: \$0\) \}\) \{\s*finish\(ParkingRestore\(/))
    }

    // MARK: The documents

    @Test func theDocumentListsEverySetting() throws {
        let document = try String(contentsOf: Self.root.appending(path: "docs/settings.md"), encoding: .utf8)
        let expected = Setting.allCases.map {
            "| `\($0.rawValue)` | \($0.standardText) | \($0.rangeText) | \($0.definition.purpose) |"
        }
        let rows = document.split(separator: "\n").map(String.init).filter { row in
            ["parking", "rescue", "check", "testApps"].contains { row.hasPrefix("| `\($0).") }
        }
        #expect(rows == expected, "The table should be:\n\(expected.joined(separator: "\n"))")
        #expect(Set(Setting.allCases.map(\.group)) == ["parking", "rescue", "check", "testApps"])
    }

    @Test func theExampleInTheDocumentWorks() throws {
        let document = try String(contentsOf: Self.root.appending(path: "docs/settings.md"), encoding: .utf8)
        let examples = document.components(separatedBy: "```json\n").dropFirst().compactMap { $0.components(separatedBy: "```").first }
        // The text says that this gives a slow monitor 30 seconds after sleep.
        #expect(document.contains("to give a slow monitor 30 seconds after sleep:\n\n```json\n"))
        try #require(examples.count == 1)
        let settings = try Settings(json: Data(examples[0].utf8))
        #expect(settings.time(.parkingDisplayMissingAfterSleep) == .seconds(30))
        #expect(Setting.allCases.filter { settings[$0] != Settings()[$0] } == [.parkingDisplayMissingAfterSleep])
    }
}
