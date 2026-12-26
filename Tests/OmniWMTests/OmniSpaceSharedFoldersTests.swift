// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import OmniWMIPC
import XCTest

@MainActor
final class OmniSpaceSharedFoldersTests: XCTestCase {
    private var home: URL!

    override func setUp() async throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniSpaceSharedFolders-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testEverySettingsOperationLeavesTheToolsFileUnchanged() throws {
        let paths = OmniWMStoragePaths.resolve(environment: [:], homeDirectory: home)
        let folder = paths.configDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let toolsFile = folder.appendingPathComponent("ospark.json")
        let contents = Data("{ \"waitSeconds\": 5, \"unknown\": [1, 2] }\n".utf8)
        try contents.write(to: toolsFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: toolsFile.path)
        let before = try attributes(of: toolsFile)
        func assertUnchanged(_ step: String) throws {
            XCTAssertEqual(try Data(contentsOf: toolsFile), contents, step)
            XCTAssertEqual(try attributes(of: toolsFile), before, step)
        }

        try Data("[gaps]\nsize = 21\n".utf8).write(to: folder.appendingPathComponent("settings.toml"))
        let imported = TOMLImportLaunch.run(
            configDirectory: folder,
            settings: { _ in (Data("return { gaps = { size = 21 } }\n".utf8), TOMLImportReport()) },
            shell: { _ in (Data("return {}\n".utf8), TOMLImportReport()) }
        )
        XCTAssertNil(imported.settingsFailure)
        try assertUnchanged("import")

        let persistence = SettingsFilePersistence(directory: folder, startWatching: false, deferSaves: false)
        let settings = SettingsStore(
            persistence: persistence,
            runtimeState: RuntimeStateStore(directory: paths.stateDirectory, deferSaves: false),
            autosaveEnabled: false
        )
        try assertUnchanged("load")
        var export = persistence.load()
        export.gaps.size = 12
        try persistence.saveImmediately(export)
        XCTAssertEqual(persistence.load().gaps.size, 12)
        try assertUnchanged("save")
        settings.resetHotkeysToDefaults()
        settings.flushNow()
        try assertUnchanged("reset")

        ConfigAuthoringFiles.install(in: folder)
        try assertUnchanged("definitions")
        let shell = ShellWidgetHost.shellDirectory(in: folder)
        let widget = shell.appendingPathComponent("\(ShellDefaults.profile)/widgets/omniwm/init.luau")
        try FileManager.default.createDirectory(
            at: widget.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data("-- edited\n".utf8).write(to: widget)
        XCTAssertEqual(ShellDefaults.sync(into: shell).count, 1)
        try assertUnchanged("shell defaults and their backups")

        try Data("not settings".utf8).write(to: folder.appendingPathComponent("settings.luau"))
        _ = SettingsFilePersistence(directory: folder, startWatching: false, deferSaves: false).loadOutcome()
        try assertUnchanged("broken settings")
        try FileManager.default.removeItem(at: folder.appendingPathComponent("settings.luau"))
        _ = try SettingsFilePersistence(directory: folder, startWatching: false, deferSaves: false)
            .createSettingsFileIfMissing()
        try assertUnchanged("defaults")
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appendingPathComponent(".config/omniwm").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appendingPathComponent(".local/state/omniwm").path))
    }

    func testConnectionHasItsOwnFolder() {
        for unset in [nil, ""] {
            let path = IPCSocketPath.resolvedPath(override: unset)
            XCTAssertTrue(path.hasSuffix("/Library/Application Support/works.summitcode.omnispacewm/ipc.sock"), path)
            XCTAssertFalse(path.contains("com.barut"))
        }
    }

    func testConnectionIsOursAlsoWithAPathThatOmniWMUsesToo() throws {
        let shared = "/tmp/shared/ipc.sock"
        let path = IPCSocketPath.resolvedPath(override: shared)
        XCTAssertEqual(path, "/tmp/shared/ipc.sock.omnispacewm")
        XCTAssertEqual(IPCSocketPath.secretPath(forSocketPath: path), "/tmp/shared/ipc.sock.omnispacewm.secret")

        let previous = getenv(IPCSocketPath.environmentKey).map { String(cString: $0) }
        defer {
            if let previous {
                setenv(IPCSocketPath.environmentKey, previous, 1)
            } else {
                unsetenv(IPCSocketPath.environmentKey)
            }
        }
        setenv(IPCSocketPath.environmentKey, shared, 1)
        XCTAssertEqual(IPCSocketPath.resolvedPath(), path)
    }

    func testTerminalSocketsFitForALongAccountName() {
        let paths = [KittyQuickAccessTerminal.defaultSocketPath(), FootQuickAccessTerminal.defaultSocketPath()]
        let folder = URL(fileURLWithPath: IPCSocketPath.resolvedPath()).deletingLastPathComponent().path
        let longFolder = "/Users/" + String(repeating: "a", count: 26)
            + "/Library/Application Support/works.summitcode.omnispacewm"
        for path in paths {
            XCTAssertTrue(path.hasPrefix(folder + "/"), path)
            let length = (longFolder + path.dropFirst(folder.count)).utf8.count
            XCTAssertLessThanOrEqual(length, ExternalTerminalProcess.maximumSocketPathLength, path)
        }
    }

    private struct Attributes: Equatable {
        let inode: UInt64?
        let permissions: Int?
        let modified: Date?
    }

    private func attributes(of file: URL) throws -> Attributes {
        let values = try FileManager.default.attributesOfItem(atPath: file.path)
        return Attributes(
            inode: (values[.systemFileNumber] as? NSNumber)?.uint64Value,
            permissions: (values[.posixPermissions] as? NSNumber)?.intValue,
            modified: values[.modificationDate] as? Date
        )
    }
}
