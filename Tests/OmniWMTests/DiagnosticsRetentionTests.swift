// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class DiagnosticsRetentionTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("retention-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ name: String, in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent(name, isDirectory: false)
        try Data("x".utf8).write(to: url)
        return url
    }

    private func names(in dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .map(\.lastPathComponent)
            .sorted()
    }

    private func setModified(_ date: Date, for url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    func testWipeRemovesAllDiagnosticsFilesAndKeepsOthers() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        _ = try write("omnispacewm-trace-1.log", in: dir)
        _ = try write("omnispacewm-diagnostics-1.log", in: dir)
        _ = try write("omnispacewm-crash-1.log", in: dir)
        _ = try write("omnispacewm-performance-1.log", in: dir)
        _ = try write("keep.txt", in: dir)

        DiagnosticsRetention.wipe(directory: dir)

        XCTAssertEqual(names(in: dir), ["keep.txt"])
    }

    func testWipeWithPrefixesKeepsTraces() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        _ = try write("omnispacewm-trace-1.log", in: dir)
        _ = try write("omnispacewm-diagnostics-1.log", in: dir)
        _ = try write("omnispacewm-crash-1.log", in: dir)

        DiagnosticsRetention.wipe(directory: dir, prefixes: ["omnispacewm-diagnostics-", "omnispacewm-crash-"])

        XCTAssertEqual(names(in: dir), ["omnispacewm-trace-1.log"])
    }

    func testWipeKeepingNewestRetainsMostRecentCaptures() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        var urls: [URL] = []
        for index in 0 ..< 8 {
            let url = try write("omnispacewm-performance-\(index).log", in: dir)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 1000 + Double(index))],
                ofItemAtPath: url.path
            )
            urls.append(url)
        }

        DiagnosticsRetention.wipe(
            directory: dir,
            prefixes: ["omnispacewm-performance-"],
            keepingNewest: 3
        )

        XCTAssertEqual(
            names(in: dir),
            ["omnispacewm-performance-5.log", "omnispacewm-performance-6.log", "omnispacewm-performance-7.log"]
        )
    }

    func testWipeExceptPreservesExcludedURL() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        _ = try write("omnispacewm-diagnostics-old.log", in: dir)
        let keep = try write("omnispacewm-diagnostics-new.log", in: dir)

        DiagnosticsRetention.wipe(directory: dir, prefixes: ["omnispacewm-diagnostics-"], except: [keep])

        XCTAssertEqual(names(in: dir), ["omnispacewm-diagnostics-new.log"])
    }

    func testStaleTemporaryCleanupIsNarrowAndAgeBounded() throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date()
        let lifetime = DiagnosticsRetention.temporaryLifetime
        let staleTrace = try write(".omnispacewm-trace-old.tmp", in: dir)
        let stalePerformance = try write(".omnispacewm-performance-old.tmp", in: dir)
        let recentTrace = try write(".omnispacewm-trace-recent.tmp", in: dir)
        let unrelatedHidden = try write(".omniwm-other-old.tmp", in: dir)
        let visibleTemporary = try write("omnispacewm-trace-old.tmp", in: dir)
        for url in [staleTrace, stalePerformance, unrelatedHidden, visibleTemporary] {
            try setModified(now.addingTimeInterval(-2 * lifetime), for: url)
        }
        try setModified(now.addingTimeInterval(-lifetime / 2), for: recentTrace)

        DiagnosticsRetention.removeStaleTemporaryFiles(directory: dir, now: now)

        XCTAssertEqual(
            names(in: dir),
            [
                ".omnispacewm-trace-recent.tmp",
                ".omniwm-other-old.tmp",
                "omnispacewm-trace-old.tmp"
            ]
        )
    }
}
