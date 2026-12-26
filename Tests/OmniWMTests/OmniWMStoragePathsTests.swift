// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class OmniWMStoragePathsTests: XCTestCase {
    func testStorageUsesOurOwnDirectories() {
        let home = URL(fileURLWithPath: "/Users/contributor", isDirectory: true)
        let paths = OmniWMStoragePaths.resolve(environment: [:], homeDirectory: home)
        XCTAssertEqual(paths.configDirectory.path, "/Users/contributor/.config/omnispacewm")
        XCTAssertEqual(paths.stateDirectory.path, "/Users/contributor/.local/state/omnispacewm")
        XCTAssertEqual(paths.diagnosticsDirectory.path, "/Users/contributor/.local/state/omnispacewm/diagnostics")
    }

    func testAbsoluteXDGOverridesKeepOurDirectoryName() {
        let paths = OmniWMStoragePaths.resolve(
            environment: ["XDG_CONFIG_HOME": "/custom/config/", "XDG_STATE_HOME": "/custom/state/"],
            homeDirectory: URL(fileURLWithPath: "/Users/contributor", isDirectory: true)
        )

        XCTAssertEqual(paths.configDirectory.path, "/custom/config/omnispacewm")
        XCTAssertEqual(paths.stateDirectory.path, "/custom/state/omnispacewm")
    }

    func testInvalidXDGOverridesUseDefaultBaseDirectories() {
        for invalidPath in ["", "relative/path", "~/custom"] {
            let home = URL(fileURLWithPath: "/Users/contributor", isDirectory: true)
            let paths = OmniWMStoragePaths.resolve(
                environment: ["XDG_CONFIG_HOME": invalidPath, "XDG_STATE_HOME": invalidPath],
                homeDirectory: home
            )
            let defaults = OmniWMStoragePaths.resolve(environment: [:], homeDirectory: home)

            XCTAssertEqual(paths, defaults, invalidPath)
        }
    }

    @MainActor
    func testOfficialOmniWMSettingsAndStateStayIndependent() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMStoragePathsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let officialPaths = OmniWMStoragePaths(
            configDirectory: home.appendingPathComponent(".config/omniwm", isDirectory: true),
            stateDirectory: home.appendingPathComponent(".local/state/omniwm", isDirectory: true)
        )
        let ownPaths = OmniWMStoragePaths.resolve(environment: [:], homeDirectory: home)
        let officialSettings = SettingsFilePersistence(
            directory: officialPaths.configDirectory, startWatching: false, deferSaves: false
        )
        let ownSettings = SettingsFilePersistence(
            directory: ownPaths.configDirectory, startWatching: false, deferSaves: false
        )
        var officialExport = officialSettings.load()
        officialExport.gaps.size = 12
        try officialSettings.saveImmediately(officialExport)
        var ownExport = ownSettings.load()
        ownExport.gaps.size = 24
        try ownSettings.saveImmediately(ownExport)

        XCTAssertEqual(officialSettings.load().gaps.size, 12)
        XCTAssertEqual(ownSettings.load().gaps.size, 24)

        let officialState = RuntimeStateStore(directory: officialPaths.stateDirectory, deferSaves: false)
        officialState.updaterSkippedReleaseTag = "official"
        let ownState = RuntimeStateStore(directory: ownPaths.stateDirectory, deferSaves: false)
        XCTAssertNil(ownState.updaterSkippedReleaseTag)
        ownState.updaterSkippedReleaseTag = "own"

        XCTAssertEqual(
            RuntimeStateStore(directory: officialPaths.stateDirectory, deferSaves: false).updaterSkippedReleaseTag,
            "official"
        )
        XCTAssertEqual(
            RuntimeStateStore(directory: ownPaths.stateDirectory, deferSaves: false).updaterSkippedReleaseTag,
            "own"
        )
    }
}
