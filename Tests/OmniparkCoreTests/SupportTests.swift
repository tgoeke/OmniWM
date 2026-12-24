import AppKit
import Foundation
import Testing
@testable import OmniparkCore

@Suite struct ArgumentTests {
    @Test func gather() throws {
        #expect(try GatherOptions(parsing: []) == GatherOptions())
        let options = try GatherOptions(parsing: ["--force", "--dry-run", "--all"])
        #expect(options.all && options.dryRun && options.force && !options.help)
        #expect(try GatherOptions(parsing: ["-h"]).help)
        #expect(throws: UsageError.self) { try GatherOptions(parsing: ["--al"]) }
        #expect(throws: UsageError.self) { try GatherOptions(parsing: ["all"]) }
    }

    @Test func parkCommands() throws {
        #expect(try ParkCommand(parsing: ["plan"]) == .plan)
        #expect(try ParkCommand(parsing: ["restore"]) == .restore)
        #expect(try ParkCommand(parsing: ["own"]) == .own(.init()))
        #expect(try ParkCommand(parsing: ["own", "--put-back", "--hold", "2.5"]) == .own(.init(holdMinutes: 2.5, putBack: true)))
        #expect(try ParkCommand(parsing: ["apps", "--apps", "Notes, Proton Mail ,,com.x.y", "--hold", "10", "--apps", "Slack"])
            == .apps(["Notes", "Proton Mail", "com.x.y", "Slack"], .init(holdMinutes: 10)))
    }

    /// Asking for help must never start a test.
    @Test(arguments: [["--help"], ["help"], ["own", "--help"], ["apps", "--apps", "Notes", "-h"], ["bogus", "--help"]])
    func helpWins(_ arguments: [String]) throws { #expect(try ParkCommand(parsing: arguments) == .help) }

    @Test(arguments: [
        [], ["bogus"], ["plan", "--hold", "5"], ["restore", "--put-back"], ["own", "--apps", "Notes"], ["own", "extra"], ["own", "--hold"],
        ["own", "--hold", "0"], ["own", "--hold", "-1"], ["own", "--hold", "nan"], ["own", "--hold", "inf"], ["own", "--hold", "241"],
        ["own", "--hold", "--put-back"], ["apps"], ["apps", "--apps"], ["apps", "--apps", " , "], ["apps", "--apps", "--hold", "5"],
    ])
    func mistakesAreRejected(_ arguments: [String]) { #expect(throws: UsageError.self) { try ParkCommand(parsing: arguments) } }
}

@Suite struct ResolveTests {
    private let running = [
        RunningApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", pid: 1),
        RunningApp(name: "Notes", bundleID: "com.apple.Notes", pid: 2),
        RunningApp(name: "Twin", bundleID: "a.twin", pid: 3), RunningApp(name: "Twin", bundleID: "b.twin", pid: 4),
    ]

    @Test func byNameOrBundleID() throws {
        #expect(try RunningApp.resolve(["slack", "com.apple.notes"], among: running).map(\.pid) == [1, 2])
        #expect(try RunningApp.resolve(["Slack", "com.tinyspeck.slackmacgap"], among: running).map(\.pid) == [1])
        #expect(try RunningApp.resolve(["b.twin"], among: running).map(\.pid) == [4])
    }

    @Test(arguments: ["Teams", "Sla", "Twin"]) func missingPartialOrAmbiguous(_ name: String) {
        #expect(throws: UsageError.self) { try RunningApp.resolve([name], among: running) }
    }
}

@Suite struct SavedFramesTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("omnipark-\(UUID().uuidString)")
    private var folders: Folders { Folders(environment: ["OMNIPARK_DIR": folder.path]) }
    private let sample = SavedFrames(bootSession: "boot", savedAt: Date(timeIntervalSince1970: 1), windows: [
        .init(windowID: 7, pid: 8, bundleID: "a.b", app: "App", frame: CGRect(x: -2160, y: -1890.5, width: 100, height: 200)),
    ])

    @Test func roundTripIsPrivate() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folders.frames
        #expect(try file.read() == nil)
        try file.write(sample)
        try file.write(sample) // replaces
        #expect(try file.read() == sample)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.url.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["saved-frames.json"])
        try file.remove()
        #expect(!file.exists)
        try file.remove()
    }

    @Test func holdsNoTitles() throws {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sample)) as? [String: Any]
        let window = (object?["windows"] as? [[String: Any]])?.first
        #expect(Set(window?.keys.map { $0 } ?? []) == ["windowID", "pid", "bundleID", "app", "frame"])
    }

    @Test func damageIsAnErrorNotAnEmptyFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: folders.frames.url)
        #expect(throws: (any Error).self) { try folders.frames.read() }
    }

    @Test func defaultFolders() {
        let folders = Folders(environment: [:], home: URL(fileURLWithPath: "/h"))
        #expect(folders.frames.url.path == "/h/Library/Application Support/omnipark/saved-frames.json")
        #expect(folders.logs.path == "/h/Library/Logs/omnipark")
    }
}

@Suite struct RescueCommandTests {
    private func locate(_ existing: Set<String>) -> String? {
        RescueCommand.locate(executable: URL(fileURLWithPath: "/build/parktest"), path: "/usr/bin:/opt/bin", home: URL(fileURLWithPath: "/h")) {
            existing.contains($0)
        }
    }

    @Test func prefersTheOneNextToParktest() {
        #expect(locate(["/opt/bin/gather-windows", "/build/gather-windows"]) == "/build/gather-windows")
        #expect(locate(["/opt/bin/gather-windows"]) == "/opt/bin/gather-windows")
        #expect(locate(["/h/.local/bin/gather-windows"]) == "/h/.local/bin/gather-windows")
        #expect(locate([]) == nil)
    }
}

@Suite struct IdentityTests {
    @Test func identityIsNonzeroAndMatched() {
        #expect(ParkingIdentity.vendor != 0 && ParkingIdentity.product != 0 && ParkingIdentity.serial != 0)
        #expect(ParkingIdentity.matches(vendor: ParkingIdentity.vendor, product: ParkingIdentity.product))
        #expect(!ParkingIdentity.matches(vendor: 1715, product: ParkingIdentity.product))
    }
}

@Suite struct FindingsTests {
    private let frame = CGRect(x: 0, y: 0, width: 800, height: 600)

    private func tested() -> Findings {
        var window = Findings.Window(label: "Slack", original: frame)
        window.parked = CGRect(x: 5068, y: 1977, width: 800, height: 600)
        window.isHeld = true
        window.final = frame
        window.isFinalReachable = true
        var findings = Findings()
        findings.windows = [window]
        findings.watchedSeconds = 20
        findings.displaysDifferAtEnd = false
        return findings
    }

    @Test func goodRun() {
        let findings = tested(), lines = findings.lines
        #expect(findings.windowsReturned && findings.isGood && findings.canForgetPositions)
        #expect(lines[1].contains("Yes, all 1, over 20 seconds. Sleep and wake was not tested."))
        #expect(lines[2].hasSuffix("Yes, all 1."))
        #expect(lines[3].contains("Not seen in this run"))
        #expect(lines[4].hasSuffix("Yes."))
    }

    @Test func nothingParkedClaimsNothing() {
        var findings = Findings()
        findings.windows = [.init(label: "Slack", original: frame)]
        #expect(!findings.windowsReturned)
        #expect(findings.lines[1].hasSuffix("Not tested."))
        #expect(findings.lines[2].hasSuffix("Not tested."))
        #expect(findings.lines[4].contains("Not checked"))
    }

    @Test func problemsAreNamed() {
        var findings = tested()
        findings.windows[0].wandered = true
        findings.windows[0].parked?.size.width = 700
        findings.windows[0].final = CGRect(x: 0, y: 0, width: 700, height: 600)
        findings.sleeps = 1
        findings.displayChanges = ["LG moved"]
        #expect(!findings.windowsReturned)
        #expect(findings.lines[1].contains("No. These did not stay: Slack"))
        #expect(findings.lines[1].contains("slept 1 time"))
        #expect(findings.lines[2].contains("Slack: was (0, 0) 800x600, now (0, 0) 700x600"))
        #expect(findings.lines[2].contains("Changed size while parked: Slack"))
        #expect(findings.lines[4].contains("did not stay put throughout"))
        findings.displaysDifferAtEnd = true
        #expect(findings.lines[4].contains("No. They are different now."))
    }

    @Test(arguments: [
        { (f: inout Findings) in f.windows[0].isHeld = false },
        { (f: inout Findings) in f.windows[0].wandered = true },
        { (f: inout Findings) in f.windows[0].parked = nil },
        { (f: inout Findings) in f.windows[0].isUncertain = true },
        { (f: inout Findings) in f.windows[0].isFinalReachable = false },
        { (f: inout Findings) in f.windows[0].final = nil },
        { (f: inout Findings) in f.parkingLost = true },
        { (f: inout Findings) in f.displaysDifferAtEnd = true },
        { (f: inout Findings) in f.displaysDifferAtEnd = nil },
        { (f: inout Findings) in f.watchedSeconds = 0 },
        { (f: inout Findings) in f.windows = [] },
    ] as [@Sendable (inout Findings) -> Void])
    func anyBadAnswerMakesTheRunBad(_ change: @Sendable (inout Findings) -> Void) {
        var findings = tested()
        change(&findings)
        #expect(!findings.isGood)
    }

    @Test func windowsThatWereNotParkedAreNamed() {
        var findings = tested()
        findings.windows.append(.init(label: "Notes", original: frame))
        for line in findings.lines[1...2] {
            #expect(line.contains("Yes for 1 of 2"))
            #expect(line.contains("Not tested, because parking could not be confirmed: Notes."))
        }
        #expect(!findings.isGood)
    }

    @Test func positionsAreKeptUntilEachWindowIsBackOrClosed() {
        var findings = tested()
        findings.windows[0].final = nil
        #expect(findings.canForgetPositions) // closed
        findings.isWindowListKnown = false
        #expect(!findings.canForgetPositions)
        #expect(findings.lines[2].contains("macOS gave no window list"))
        findings = tested()
        findings.windows[0].isUncertain = true
        #expect(!findings.canForgetPositions)
        #expect(findings.lines[2].contains("Slack: not confirmed"))
        findings = tested()
        findings.windows[0].isFinalReachable = false // the application accepted a place that is on no display
        #expect(!findings.canForgetPositions && !findings.windowsReturned)
        #expect(findings.lines[2].contains("Slack: out of reach"))
    }
}

@Suite struct ReturnRulesTests {
    private let original = CGRect(x: -2000, y: 0, width: 1600, height: 1000) // on the U32J59x
    private let parked = CGRect(x: 5068, y: 1977, width: 1600, height: 1000)

    private func step(_ now: ReturnRules.Whereabouts, uncertain: Bool = false, displays: [CGRect] = Desk.all, area: CGRect? = Desk.pa)
        -> ReturnRules.Step {
        ReturnRules.step(original: original, now: now, isUncertain: uncertain, index: 0, usable: displays, parking: Desk.parking, area: area)
    }

    @Test func ordinaryReturn() {
        #expect(step(.at(parked)) == .putBack)
        #expect(step(.at(original)) == .nothing)
        #expect(step(.closed) == .nothing)
    }

    @Test func aTimedOutMoveIsAlwaysCountered() {
        #expect(step(.at(original), uncertain: true) == .putBack)
        #expect(step(.closed, uncertain: true) == .nothing)
    }

    @Test func noWindowListIsNotAClosedWindow() {
        #expect(step(.unknown) == .putBack)
        #expect(ReturnRules.Whereabouts(id: 1, in: nil) == .unknown)
        #expect(ReturnRules.Whereabouts(id: 1, in: []) == .closed)
        let window = ServerWindow(id: 1, pid: 1, owner: "App", bounds: parked, isOnScreen: true)
        #expect(ReturnRules.Whereabouts(id: 1, in: [window]) == .at(parked))
    }

    @Test func aMissingDisplaySendsTheWindowToTheMainOne() throws {
        let left = [Desk.pa, Desk.typeC, Desk.lg]
        for (now, uncertain) in [(ReturnRules.Whereabouts.at(parked), false), (.at(original), false), (.unknown, false), (.at(Desk.pa), true)] {
            guard case let .place(frame) = step(now, uncertain: uncertain, displays: left) else { Issue.record("\(now)"); continue }
            #expect(Desk.pa.contains(frame) && frame.size == original.size)
        }
        // macOS already moved it somewhere visible, so leave it there.
        #expect(step(.at(CGRect(x: 200, y: 200, width: 1600, height: 1000)), displays: left) == .nothing)
    }

    @Test func withoutDisplaysTheOriginalPlaceIsTheBestGuess() { #expect(step(.at(parked), displays: [], area: nil) == .putBack) }
}

@Suite struct QuitGuardTests {
    @MainActor @Test func aQuitRequestIsRecordedAndRefused() {
        var requests = 0
        let quitGuard = QuitGuard { requests += 1 }
        #expect(quitGuard.applicationShouldTerminate(.shared) == .terminateCancel)
        #expect(requests == 1)
    }
}

@Suite struct ParallelTests {
    @Test func aStuckJobDoesNotHoldUpTheOthers() {
        let started = ContinuousClock.now
        let results = Parallel.run([0, 1, 2], seconds: 0.5) { n -> Int in
            if n == 1 { Thread.sleep(forTimeInterval: 5) }
            return n * 10
        }
        #expect(results == [0, nil, 20])
        #expect(ContinuousClock.now - started < .seconds(3))
    }

    @Test func finishedItemsOfASlowGroupCount() {
        let results = Parallel.run(groups: [[1, 2, 3], [4]], seconds: 0.5) { n -> Int in
            if n == 2 { Thread.sleep(forTimeInterval: 5) }
            return n * 10
        } stop: { _ in false }
        #expect(results == [[10, nil, nil], [40]])
    }

    @Test func stopLeavesOutTheRestOfItsGroupOnly() {
        let results = Parallel.run(groups: [[1, 2, 3], [4, 5]], seconds: 5, { $0 * 10 }) { $0 == 20 }
        #expect(results == [[10, 20, nil], [40, 50]])
    }
}
