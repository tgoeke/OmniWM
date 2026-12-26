// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
@testable import OmniWMCtl
import OmniWMIPC
import XCTest

/// Finds a text with the old name that somebody could see, also one that a later OmniWM release brings.
/// Change such a text to OmniSpaceWM or `osctl`. Add it to `kept` only if it means the original project
/// or is an internal name.
final class VisibleNameTests: XCTestCase {
    private struct Text {
        let line: Int
        let content: String
    }

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Internal identifiers and the original project's own addresses, in every file.
    private static let keptEverywhere = [
        #"com\.barut\.OmniWM\.(?!dev\b)[A-Za-z.-]+"#,
        #"\bOmniWM[.-][A-Z][A-Za-z.]+"#,
        #"https://github\.com/OmniNull/OmniWM(?![A-Za-z/]*/releases)"#,
        #"https://omniwm\.app"#
    ]

    /// Texts that keep the old name, by file. Each entry must still be in its file.
    private static let kept: [String: [String]] = [
        "OmniWM/App/LaunchConflictChecker.swift": ["OmniWM", "com.barut.OmniWM", "com.barut.OmniWM.dev"],
        "OmniWM/Core/AppTheming/AppThemeBuiltIns+Neovim.swift": [
            #"    local events = vim.api.nvim_create_augroup("OmniWM", { clear = true })"#
        ],
        "OmniWM/Core/AppTheming/AppThemeOutputPolicy.swift": ["omniwm-dev"],
        "OmniWM/Core/Diagnostics/Log.swift": ["com.barut.OmniWM"],
        "OmniWM/Core/ExternalClaims/ExternalClaimLifecycle.swift": [
            "OmniWM or another OmniSpaceWM is providing External Claims."
        ],
        "OmniWM/Core/Launcher/LauncherHelperExecutable.swift": ["omniwmctl"],
        "OmniWM/Core/Shell/CommunityCatalog+Inventory.swift": ["Needs OmniWM * or later"],
        "OmniWM/Core/Shell/ShellGitHubStyleSource.swift": ["OmniWM"],
        "OmniWM/Core/Shell/ShellStyleManifest.swift": ["needs OmniWM * or later"],
        "OmniWM/UI/AdvancedSettingsPage.swift": ["OmniWM’s Shell Documentation"],
        "OmniWM/UI/AppThemingSettingsPage.swift": ["OmniWM’s App Theming guide"],
        "OmniWM/UI/CommunityRecipeConfirmation.swift": ["Not reviewed: nobody at OmniWM checked this package."],
        "OmniWM/UI/CommunityView.swift": ["Not reviewed: nobody at OmniWM checked this package."],
        "OmniWM/UI/HiddenBar/NativeMenuBarHider.swift": ["com.barut.OmniWM"],
        "OmniWM/UI/OmniSpaceAboutWindowController.swift": [
            OmniSpaceAbout.statement, OmniSpaceAbout.license, "OmniWM, the original project"
        ],
        "OmniWM/UI/SponsorsView.swift": [
            "OmniWM Sponsors", "Become an OmniWM Sponsor", "Become an OmniWM sponsor on GitHub",
            "These people and companies support OmniWM, the project that OmniSpaceWM is based on."
        ],
        "OmniWM/UI/SponsorsWindowController.swift": ["OmniWM Sponsors"],
        "OmniWM/UI/StatusBar/StatusMenuItemPresentation.swift": ["OmniWM Sponsors"],
        "OmniWM/UI/StatusBar/StatusMenuView.swift": ["OmniWM Sponsors", "OmniWM on GitHub", "Sponsor OmniWM on GitHub"],
        "OmniWMExternalClaims/ClaimFiles.swift": ["Library/Application Support/com.barut.OmniWM/external-claims"]
    ]

    func testNoVisibleTextHasTheOldName() throws {
        let sources = Self.root.appendingPathComponent("Sources")
        var used: [String: Set<String>] = [:]
        var problems: [String] = []
        for file in try Self.files(in: sources, extensions: ["swift"]) {
            let path = String(file.path.dropFirst(sources.path.count + 1))
            guard !file.lastPathComponent.hasPrefix("ScriptARC") else { continue }
            let source = try String(contentsOf: file, encoding: .utf8)
            guard Self.mayHaveOldName(in: source) else { continue }
            for text in Self.literals(in: source) where Self.hasOldName(text.content) {
                if Self.kept[path]?.contains(text.content) == true {
                    used[path, default: []].insert(text.content)
                } else {
                    problems.append("\(path):\(text.line): \(text.content)")
                }
            }
        }
        XCTAssertEqual(problems, [])
        for (path, texts) in Self.kept {
            XCTAssertEqual(Set(texts).subtracting(used[path] ?? []), [], "\(path) no longer has these kept texts")
        }
    }

    func testShippedFilesDoNotShowTheOldName() throws {
        let app = Self.root.appendingPathComponent("Sources/OmniWM")
        var files = [Self.root.appendingPathComponent("Info.plist")]
        for folder in ["Resources", "ShellDefault"] {
            files += try Self.files(
                in: app.appendingPathComponent(folder), extensions: ["luau", "py", "pl", "json", "md", "txt"]
            )
        }
        XCTAssertGreaterThan(files.count, 10)
        let internalNames = ["OmniWM::NowPlaying::run", "export type OmniWMSettings", ": OmniWMSettings"]
        var problems: [String] = []
        for file in files {
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
                .enumerated()
            {
                guard !line.contains("Copyright (C)") else { continue }
                let text = internalNames.reduce(line) { $0.replacingOccurrences(of: $1, with: "") }
                if Self.hasOldName(text) { problems.append("\(file.lastPathComponent):\(index + 1): \(line)") }
            }
        }
        XCTAssertEqual(problems, [])
    }

    func testCommandLineShowsOnlyOsctl() {
        var texts = [CLIShell.bash, .zsh, .fish, .nu].map(CLICompletionGenerator.script(for:))
        texts.append(CLIParser.usageText)
        for text in texts {
            XCTAssertTrue(text.contains("osctl"))
            XCTAssertFalse(Self.hasOldName(text), text)
        }
    }

    func testAppIdentityAndPermissionTextsAreOurs() throws {
        let data = try Data(contentsOf: Self.root.appendingPathComponent("Info.plist"))
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        for key in ["CFBundleName", "CFBundleDisplayName", "CFBundleExecutable"] {
            XCTAssertEqual(info[key] as? String, "OmniSpaceWM", key)
        }
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, "works.summitcode.omnispacewm")
        let permissions = info.filter { $0.key.hasSuffix("UsageDescription") }
        XCTAssertGreaterThan(permissions.count, 5)
        for (key, value) in permissions {
            XCTAssertTrue((value as? String)?.contains("OmniSpaceWM") == true, key)
        }
    }

    func testInformationWindowGivesCredit() {
        XCTAssertEqual(OmniSpaceAbout.name, "OmniSpaceWM")
        for part in ["independent remix", "based on OmniWM and Spaceman", "not an official version of either"] {
            XCTAssertTrue(OmniSpaceAbout.statement.contains(part), part)
        }
        XCTAssertTrue(OmniSpaceAbout.links.contains { $0.address == "https://github.com/OmniNull/OmniWM" })
        XCTAssertTrue(OmniSpaceAbout.links.contains { $0.address == "https://github.com/anomalyco/spaceman" })
    }

    func testScanFindsEveryFormOfTheOldName() {
        let source = ##"""
        // "OmniWM in a comment"
        /* "OmniWM" /* nested */ "OmniWM" */
        let a = "Quit OmniWM"
        let b = "\(OmniWMThing.name) and \(call("inner omniwmctl")) end"
        let c = """
          first
          Run omniwmctl now
          """
        let d = #"raw "OmniWM" text"#
        let e = "escaped \" quote" + OmniWMName.value
        let f = "~/.config/omniwm/x"
        """##
        let found = Self.literals(in: source).filter { Self.hasOldName($0.content) }
        XCTAssertEqual(found.map(\.line), [3, 4, 7, 9, 11])
        XCTAssertEqual(found.first?.content, "Quit OmniWM")
        for text in [
            "OmniWM’s",
            "omniwm-dev",
            "com.barut.OmniWM", "com.barut.OmniWM.dev", "OmniWM-managed",
            "/OmniWM.app",
            "state/omniwm/x",
            "OMNIWM",
            "brew upgrade --cask omniwm", "brew install omninull/tap/omniwm",
            "github.com/OmniNull/OmniWM/releases"
        ] {
            XCTAssertTrue(Self.hasOldName(text), text)
        }
        for text in [
            "OmniSpaceWM", "osctl", "OMNIWM_SOCKET", "omniwm.run", "com.barut.OmniWM.shell.audio",
            "https://omniwm.app/guides/", "https://github.com/OmniNull/OmniWM"
        ] {
            XCTAssertFalse(Self.hasOldName(text), text)
        }
    }

    /// Skips a file whose only mentions are the license header, imports and names in code.
    private static func mayHaveOldName(in source: String) -> Bool {
        source.contains("\"\"\"") || source.split(separator: "\n").contains {
            $0.contains("\"") && mayHaveOldName(String($0))
        }
    }

    private static func mayHaveOldName(_ text: String) -> Bool {
        text.range(of: "omniwm", options: .caseInsensitive) != nil
    }

    private static func hasOldName(_ text: String) -> Bool {
        guard mayHaveOldName(text) else { return false }
        let rest = keptEverywhere.reduce(text) {
            $0.replacingOccurrences(of: $1, with: "", options: .regularExpression)
        }
        let old = #"\bOmniWM\b|\bOMNIWM\b|omniwmctl|omniwm-dev|(config|state)/omniwm\b|\bbrew\b.*\bomniwm\b"#
        return rest.range(of: old, options: .regularExpression) != nil
    }

    private static func files(in folder: URL, extensions: Set<String>) throws -> [URL] {
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        return enumerator.compactMap { $0 as? URL }
            .filter { extensions.contains($0.pathExtension) }
            .sorted { $0.path < $1.path }
    }

    /// The text of each string literal line. Interpolated code is left out, but literals in it are included.
    private static func literals(in source: String) -> [Text] {
        var scanner = LiteralScanner(source)
        scanner.scanCode(untilParenthesis: false)
        return scanner.texts.sorted { $0.line < $1.line }
    }

    private struct LiteralScanner {
        private let bytes: [UInt8]
        private var index = 0
        private var line = 1
        private(set) var texts: [Text] = []

        init(_ source: String) {
            bytes = Array(source.utf8)
        }

        private func has(_ text: StaticString) -> Bool {
            let count = text.utf8CodeUnitCount
            guard index + count <= bytes.count else { return false }
            return (0 ..< count).allSatisfy { bytes[index + $0] == text.utf8Start[$0] }
        }

        private mutating func advance(_ count: Int = 1) {
            for _ in 0 ..< count where index < bytes.count {
                if bytes[index] == UInt8(ascii: "\n") { line += 1 }
                index += 1
            }
        }

        mutating func scanCode(untilParenthesis: Bool) {
            var depth = 0
            while index < bytes.count {
                if has("//") {
                    while index < bytes.count, bytes[index] != UInt8(ascii: "\n") { advance() }
                } else if has("/*") {
                    skipComment()
                } else if bytes[index] == UInt8(ascii: "\"") {
                    scanLiteral(hashes: 0)
                } else if bytes[index] == UInt8(ascii: "#") {
                    var end = index
                    while end < bytes.count, bytes[end] == UInt8(ascii: "#") { end += 1 }
                    let hashes = end - index
                    advance(hashes)
                    if index < bytes.count, bytes[index] == UInt8(ascii: "\"") { scanLiteral(hashes: hashes) }
                } else {
                    let byte = bytes[index]
                    advance()
                    if byte == UInt8(ascii: "(") { depth += 1 }
                    if byte == UInt8(ascii: ")") {
                        if untilParenthesis, depth == 0 { return }
                        depth -= 1
                    }
                }
            }
        }

        private mutating func skipComment() {
            var depth = 0
            repeat {
                if has("/*") {
                    depth += 1
                    advance(2)
                } else if has("*/") {
                    depth -= 1
                    advance(2)
                } else {
                    advance()
                }
            } while depth > 0 && index < bytes.count
        }

        private mutating func scanLiteral(hashes: Int) {
            let quotes = has("\"\"\"") ? 3 : 1
            advance(quotes)
            var content: [UInt8] = []
            var start = line
            func matches(_ byte: UInt8, _ count: Int, at offset: Int) -> Bool {
                offset + count <= bytes.count && bytes[offset ..< offset + count].allSatisfy { $0 == byte }
            }
            while index < bytes.count {
                if matches(UInt8(ascii: "\""), quotes, at: index),
                   matches(UInt8(ascii: "#"), hashes, at: index + quotes)
                {
                    advance(quotes + hashes)
                    break
                }
                if bytes[index] == UInt8(ascii: "\\"), matches(UInt8(ascii: "#"), hashes, at: index + 1) {
                    advance(1 + hashes)
                    if index < bytes.count, bytes[index] == UInt8(ascii: "(") {
                        advance()
                        scanCode(untilParenthesis: true)
                        content.append(UInt8(ascii: "*"))
                    } else {
                        advance()
                        content.append(UInt8(ascii: " "))
                    }
                    continue
                }
                if bytes[index] == UInt8(ascii: "\n") {
                    texts.append(Text(line: start, content: String(decoding: content, as: UTF8.self)))
                    content = []
                    advance()
                    start = line
                    continue
                }
                content.append(bytes[index])
                advance()
            }
            texts.append(Text(line: start, content: String(decoding: content, as: UTF8.self)))
        }
    }
}
