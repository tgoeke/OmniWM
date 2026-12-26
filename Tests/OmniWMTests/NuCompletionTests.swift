// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
@testable import OmniWMCtl
import OmniWMIPC
import XCTest

final class NuCompletionTests: XCTestCase {
    func testGenerationIsDeterministicAndDelegatesSelectionToTheNativeCommand() {
        let script = CLICompletionGenerator.script(for: .nu)
        XCTAssertFalse(script.contains("#{{"))
        XCTAssertTrue(script.contains("^osctl __complete nu ...$place.command | lines"))
        XCTAssertTrue(script.contains("@complete \"nu-complete osctl\""))
        XCTAssertTrue(script.contains("export extern osctl [...args: string]"))
        XCTAssertEqual(script, CLICompletionGenerator.script(for: .nu))
    }

    func testMissingNushellIsAnExplicitFailure() {
        XCTAssertThrowsError(try NuCompletionTestSupport.nuExecutable(path: "")) { error in
            XCTAssertTrue(error is MissingTestPrerequisite)
        }
    }

    func testNativeErrorsAreFailures() throws {
        for body in ["def broken [", "exit 7"] {
            do {
                _ = try NuCompletionTestSupport.run(body)
                XCTFail("Expected Nushell to fail: \(body)")
            } catch let missing as MissingTestPrerequisite {
                throw missing
            } catch {
                XCTAssertFalse(error is MissingTestPrerequisite)
            }
        }
    }

    func testModuleImportsOnlyTheExternalCommand() throws {
        let output = try NuCompletionTestSupport.run(
            "scope commands | where name =~ 'osctl' | get name | to json"
        )
        XCTAssertEqual(try JSONDecoder().decode([String].self, from: output), ["osctl"])
    }

    func testImportedCommandPreservesSpecialCharacters() throws {
        let value = "A \"quote\", a \\ path,\n\t\r\u{0001} and $'literal' 🙂"
        let output = try NuCompletionTestSupport.run("osctl \(NuCompletionTestSupport.literal(value))")
        XCTAssertEqual(output, Data((value + "\0").utf8))
    }

    func testTopLevelAndActionFamiliesUseCatalogChoices() throws {
        let cases: [(String, [String])] = [
            ("osctl ", CLICompletionCatalog.topLevelCommands),
            ("osctl query ", CLICompletionCatalog.queryNames),
            ("osctl command ", CLICompletionCatalog.commandFirstWords),
            ("osctl rule ", CLICompletionCatalog.ruleActionNames),
            ("osctl capture ", CLICompletionCatalog.captureActionNames),
            ("osctl workspace ", CLICompletionCatalog.workspaceActionNames),
            ("osctl window ", CLICompletionCatalog.windowActionNames),
            ("osctl completion ", CLIShell.allCases.map(\.rawValue)),
            ("osctl que", ["query"])
        ]
        try assertCompletions(cases)
    }

    func testWindowMarkActionAndListFlagCompletions() throws {
        try assertCompletions([
            ("osctl window mark ", CLICompletionCatalog.windowMarkActionNames),
            ("osctl window mark list ", CLICompletionCatalog.windowMarkListFlags),
            ("osctl window mark set saved ", [])
        ])
    }

    func testWindowGatherReachFlagAndValueCompletions() throws {
        let cases: [(String, [String])] = [
            ("osctl window gather ", ["--from"]),
            ("osctl window gather ow_a ", ["--from"]),
            ("osctl window gather --from ", CLICompletionCatalog.windowGatherReaches),
            ("osctl window gather --from mo", ["monitor"]),
            ("osctl window gather --from all ow_a ", [])
        ]
        try assertCompletions(cases)
    }

    func testNestedCommandsAndLiteralArguments() throws {
        let cases: [(String, [String])] = [
            ("osctl command focus ", ["left", "right", "up", "down", "previous", "down-or-left", "up-or-right"]),
            ("osctl command scratchpad ", ["assign", "toggle"]),
            ("osctl command scratchpad assign ", IPCScratchpadSlots.range.map(String.init)),
            ("osctl command scratchpad toggle ", IPCScratchpadSlots.range.map(String.init)),
            ("osctl command move-to-monitor ", ["left", "right", "up", "down"]),
            ("osctl command resize ", ["horizontal", "vertical"]),
            ("osctl command resize horizontal ", ["grow", "shrink"]),
            ("osctl capture start ", ["trace", "performance"]),
            ("osctl command resize vertical sh", ["shrink"])
        ]
        let layout = try XCTUnwrap(IPCAutomationManifest.commandDescriptors.first {
            $0.arguments.first?.kind == .layout
        })
        try assertCompletions(cases + [(
            "osctl command \(layout.commandWords.joined(separator: " ")) ",
            ["default", "niri", "dwindle"]
        )])
    }

    func testQuerySpecificFlagsAndFields() throws {
        let remaining = IPCAutomationManifest.windowFieldCatalog.filter { $0 != "id" }.map { "id,\($0)" }
        try assertCompletions([
            ("osctl query windows ", CLICompletionCatalog.queryFlagsByName["windows"] ?? []),
            ("osctl query displays --fields ", IPCAutomationManifest.displayFieldCatalog),
            ("osctl query workspaces --fields display-n", ["display-name"]),
            ("osctl query windows --fields id,ti", ["id,title"]),
            ("osctl query windows --fields id,", remaining)
        ])
    }

    func testRulesAndSubscriptionChoices() throws {
        let channels = IPCSubscriptionChannel.allCases.filter { $0 != .focus }.map { "focus,\($0.rawValue)" }
        try assertCompletions([
            ("osctl rule add ", CLICompletionCatalog.ruleDefinitionFlags),
            ("osctl rule apply ", CLICompletionCatalog.ruleApplyFlags),
            ("osctl subscribe ", CLICompletionCatalog.subscribeTokens),
            ("osctl watch ", CLICompletionCatalog.watchTokens),
            ("osctl subscribe focus,work", ["focus,workspace-bar"]),
            ("osctl watch focus,", channels)
        ])
    }

    func testGlobalAndValueTakingFlagsPreserveArgumentPositions() throws {
        let cases: [(String, [String])] = [
            ("osctl --json command resize horizontal ", ["grow", "shrink"]),
            ("osctl command --format json resize horizontal ", ["grow", "shrink"]),
            ("osctl command resize horizontal --format text ", ["grow", "shrink"]),
            ("osctl query windows --format ", ["json", "ndjson", "table", "tsv", "text"]),
            ("osctl --for", ["--format"]),
            ("osctl query windows --app ", []),
            ("osctl rule add --title-substring ", []),
            ("osctl rule add --layout ", ["auto", "tile", "float"]),
            ("osctl rule add --layout fl", ["float"]),
            ("osctl rule apply --pid ", []),
            ("osctl query windows --app 'Visual Studio Code' --fields ti", ["title"])
        ]
        try assertCompletions(cases)
    }

    func testQuotedWorkspaceTargetsCountAsOneArgument() throws {
        try assertCompletions([
            (
                "osctl workspace move-to-monitor 'Design Space' ",
                ["left", "right", "up", "down", "--force"]
            ),
            (
                "osctl workspace move-to-monitor \"Design Space\" --force --format json ",
                ["left", "right", "up", "down"]
            )
        ])
    }

    func testFreeArgumentsAndWatchChildrenDoNotGetOmniWMCompletions() throws {
        try assertCompletions([
            "osctl window focus ",
            "osctl workspace focus-name ",
            "osctl command focus-column 3 ",
            "osctl watch focus --exec ",
            "osctl watch focus --exec nu --format ",
            "osctl watch focus --exec nu --json "
        ].map { ($0, []) })
    }

    func testImportedCommandPreservesExternalArguments() throws {
        let cases: [(String, [String])] = [
            (
                "osctl workspace rename 'Design Space' '' --format json",
                ["workspace", "rename", "Design Space", "", "--format", "json"]
            ),
            (
                "osctl watch focus --exec nu -c 'print \"a b\"' --format json",
                ["watch", "focus", "--exec", "nu", "-c", "print \"a b\"", "--format", "json"]
            ),
            (
                "osctl command set-window-primary-span '-10%' --json",
                ["command", "set-window-primary-span", "-10%", "--json"]
            )
        ]
        let marker = "@@@"
        let output = try NuCompletionTestSupport.run(
            cases.map(\.0).joined(separator: "; print -n \"\(marker)\"; ")
        )
        let text = String(decoding: output, as: UTF8.self)
        let invocations = text.components(separatedBy: marker)
        guard invocations.count == cases.count else {
            return XCTFail("expected \(cases.count) invocations, got \(invocations.count): \(text)")
        }
        for (invocation, (body, expected)) in zip(invocations, cases) {
            let arguments = invocation
                .split(separator: "\0", omittingEmptySubsequences: false).dropLast().map(String.init)
            XCTAssertEqual(arguments, expected, body)
        }
    }

    func testCompletionGenerationDoesNotOpenIPC() async {
        let environment = CLIRuntimeEnvironment(
            openConnection: {
                XCTFail("Completion generation must not open IPC")
                throw POSIXError(.ENOTCONN)
            },
            sleep: { _ in
                XCTFail("Completion generation must not wait for a connection")
            }
        )
        let result = await CLIRuntime.run(arguments: ["osctl", "completion", "nu"], environment: environment)
        XCTAssertEqual(result, CLIExitCode.success.rawValue)
    }

    private func assertCompletions(
        _ cases: [(String, [String])],
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let results = try NuCompletionTestSupport.completions(cases.map(\.0))
        for (completions, (input, expected)) in zip(results, cases) {
            XCTAssertEqual(Set(completions), Set(expected), input, file: file, line: line)
        }
    }
}
