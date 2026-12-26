import Foundation
import Testing
@testable import OmniSpaceRecCore

/// Old names may appear only where `install` looks for the old login item.
@Suite struct NamingTests {
    static let allowed = "Sources/OmniSpaceRecCore/OldRecorder.swift"
    /// Any capitals, and with a space, hyphen, underscore or similar in the middle. Written so that this file does not match.
    static let oldNames = ["omni[^a-z0-9]?" + "rec", "summit" + "codeworks"]
    static let skipped: Set<String> = [".git", ".build", ".swiftpm", ".claude", "DerivedData", ".DS_Store"]

    static func matches(_ text: String) -> Int {
        oldNames.reduce(0) { count, pattern in
            let expression = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            return count + expression.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        }
    }

    @Test func noOldNameIsLeft() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let files = try #require(FileManager.default.enumerator(atPath: root.path))
        var found: [String] = [], checked = 0
        while let path = files.nextObject() as? String {
            let name = (path as NSString).lastPathComponent
            if Self.skipped.contains(name) || name.hasPrefix(".build-") {
                files.skipDescendants()
                continue
            }
            if Self.matches(path) > 0 { found.append(path) }
            // Folders cannot be read as data.
            guard let data = try? Data(contentsOf: root.appendingPathComponent(path)) else { continue }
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
