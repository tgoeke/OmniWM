// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import OmniWMAutomation
@testable import OmniWMCtl
import OmniWMIPC
import XCTest

final class CLICompletionSelectorTests: XCTestCase {
    func testValueTakingFlagsAndQuotedArgumentsKeepTheCommandPosition() {
        assertSuggestions([
            (["osctl", "--json", "command", "resize", "horizontal", ""], ["grow", "shrink"]),
            (["osctl", "command", "--format", "json", "resize", "horizontal", "sh"], ["shrink"]),
            (["osctl", "query", "windows", "--app", "Visual Studio Code", "--fields", "ti"], ["title"]),
            (["osctl", "rule", "add", "--title-substring", ""], []),
            (["osctl", "rule", "add", "--layout", "fl"], ["float"])
        ])
    }

    func testWorkspaceMovementCountsOnlyPositionalsAndExcludesUsedFlags() {
        let movement = ["osctl", "workspace", CLICompletionCatalog.workspaceMoveActionName, "Design Space"]
        let directions = CLICompletionCatalog.workspaceMoveDirections
        let flags = CLICompletionCatalog.workspaceMoveOptionalFlags
        assertSuggestions([
            (movement + [""], directions + flags),
            (movement + flags + ["--format", "json", ""], directions),
            (movement + ["left", ""], flags),
            (movement + ["left", "extra", ""], [])
        ])
    }

    func testFieldsAndChannelListsPreservePrefixesWithoutRepeatingSelections() {
        let query = ["osctl", "query", "windows", "--fields"]
        let remainingFields = IPCAutomationManifest.windowFieldCatalog.filter { $0 != "id" }.map { "id," + $0 }
        let channels = IPCSubscriptionChannel.allCases.filter { $0 != .focus }.map { "focus," + $0.rawValue }
        assertSuggestions([
            (query + ["id,ti"], ["id,title"]),
            (query + ["id,"], remainingFields),
            (["osctl", "subscribe", "focus,work"], ["focus,workspace-bar"]),
            (["osctl", "watch", "focus,"], channels)
        ])
    }

    func testGatherMarksAndNestedLiteralSlotsRemainSeparate() {
        let gather = ["osctl", "window", "gather"]
        assertSuggestions([
            (gather + ["ow_a", ""], [CLICompletionCatalog.windowGatherReachFlag]),
            (gather + [CLICompletionCatalog.windowGatherReachFlag, ""], CLICompletionCatalog.windowGatherReaches),
            (gather + [CLICompletionCatalog.windowGatherReachFlag, "all", "ow_a", ""], []),
            (["osctl", "window", "mark", "list", ""], CLICompletionCatalog.windowMarkListFlags),
            (["osctl", "window", "mark", "set", "saved", ""], []),
            (["osctl", "command", "scratchpad", "assign", ""], IPCScratchpadSlots.range.map(String.init)),
            (["osctl", "command", "resize", "vertical", ""], ["grow", "shrink"])
        ])
    }

    func testGlobalFlagsAndTheirValuesComeFromTheCatalog() {
        let formats = CLICompletionCatalog.flagValuesByName["--format"] ?? []
        let sortValues = CLICompletionCatalog.flagValuesByName["--sort"] ?? []
        assertSuggestions([
            (["osctl", "--for"], ["--format"]),
            (["osctl", "query", "windows", "--format", ""], formats),
            (["osctl", "query", "windows", "--sort", ""], sortValues),
            (["osctl", "--json", "query", "windows", "--j"], []),
            (["osctl", "completion", "n"], ["nu"])
        ])
    }

    func testWatchChildrenAndFreeArgumentsReceiveNoCandidates() {
        for words in [
            ["osctl", "watch", "focus", "--exec", ""],
            ["osctl", "watch", "focus", "--exec", "nu", "--format", ""],
            ["osctl", "window", "focus", ""],
            ["osctl", "workspace", "focus-name", ""],
            ["osctl", "command", "focus-column", "3", ""]
        ] {
            XCTAssertEqual(CLICompletionSelector.suggestions(words: words), [], words.joined(separator: " "))
        }
    }

    func testFishAppliesItsOwnCaseInsensitiveAndSubstringMatching() throws {
        for prefix in ["uery", "QUE", "que"] {
            XCTAssertEqual(
                try CLICompletionTestSupport.complete(shell: .fish, words: ["osctl", prefix]),
                ["query"], prefix
            )
        }
    }

    func testUnfilteredSelectionPreservesCommaListsAndUsedFlags() {
        XCTAssertEqual(
            CLICompletionSelector.suggestions(
                words: ["osctl", "query", "windows", "--fields", "id,ti"], filterPrefix: false
            ),
            ["id,title"]
        )
        XCTAssertEqual(
            CLICompletionSelector.suggestions(
                words: ["osctl", "subscribe", "focus,work"], filterPrefix: false
            ),
            ["focus,workspace-bar"]
        )
        let flags = CLICompletionSelector.suggestions(
            words: ["osctl", "--json", "query", "windows", "--j"], filterPrefix: false
        )
        XCTAssertFalse(flags.contains("--json"))
        XCTAssertTrue(flags.contains("--format"))
        XCTAssertEqual(
            CLICompletionSelector.suggestions(
                words: ["osctl", "watch", "focus", "--exec", "QUE"], filterPrefix: false
            ),
            []
        )
    }

    private func assertSuggestions(
        _ cases: [([String], [String])],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (words, expected) in cases {
            XCTAssertEqual(
                CLICompletionSelector.suggestions(words: words), expected.sorted(),
                words.joined(separator: " "), file: file, line: line
            )
        }
    }
}
