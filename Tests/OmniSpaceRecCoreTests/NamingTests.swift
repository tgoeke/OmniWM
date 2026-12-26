import Foundation
import Testing
@testable import OmniSpaceRecCore

/// Old names may appear only where `install` looks for the old login item.
@Suite struct NamingTests {
    static let allowed = "Sources/OmniSpaceRecCore/OldRecorder.swift"
    /// Any capitals, and with a space, hyphen, underscore or similar in the middle. Written so that this file does not match.
    static let oldNames = ["omni[^a-z0-9]?" + "rec", "summit" + "codeworks"]

    static func matches(_ text: String) -> Int {
        oldNames.reduce(0) { count, pattern in
            let expression = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            return count + expression.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        }
    }

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// A folder in a clone, a file in a worktree.
    static let isClone = FileManager.default.fileExists(atPath: root.appendingPathComponent(".git").path)

    @Test(.enabled(if: isClone, "needs a Git clone")) func noOldNameIsLeft() throws {
        // What Git tracks or would track, so that ignored local files do not matter.
        let git = ChildProcessRunner().run("/usr/bin/git", ["-C", Self.root.path, "ls-files", "-co", "--exclude-standard", "-z"], timeoutMs: 30_000, cancel: nil)
        try #require(git.end == .exited(0))
        var found: [String] = [], checked = 0
        for path in String(decoding: git.output, as: UTF8.self).split(separator: "\0").map(String.init) {
            if Self.matches(path) > 0 { found.append(path) }
            // A tracked file can have been deleted.
            guard let data = try? Data(contentsOf: Self.root.appendingPathComponent(path)) else { continue }
            checked += 1
            let count = Self.matches(String(decoding: data, as: UTF8.self))
            if path == Self.allowed {
                #expect(count == 2, "the old label, once")
            } else if count > 0 {
                found.append(path)
            }
        }
        #expect(found == [])
        #expect(checked > 30, "the project must have been found")
        #expect(OldRecorder.label == ["com", "summit" + "codeworks", "omni" + "rec"].joined(separator: "."))
    }

    @Test(arguments: ["omni", "Omni", "OMNI"], ["rec", "Rec", "REC", "-rec", "_REC", " Rec"])
    func recognizesEverySpelling(first: String, second: String) {
        #expect(Self.matches("a" + first + second + "b") == 1)
        #expect(Self.matches("OmniSpaceRec, osrec, OmniWM records, works.summitcode") == 0)
    }
}
