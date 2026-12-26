// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class MonitorRankingIntegrationTests: XCTestCase {
    func testSettingsRoundTripRetainsSameNamedDisplaysAndDefaultsClearRanking() throws {
        let settings = makeSettings()
        let ranking = [
            OutputId(displayId: 960_002, name: "Shared Display"),
            OutputId(displayId: 960_001, name: "Shared Display")
        ]
        settings.monitors.ranking = ranking
        let export = try SettingsLuauFixture.decode(SettingsLuauDocument.initialSource(settings.toExport()))
        settings.monitors.ranking = []
        settings.applyExport(export)

        XCTAssertEqual(settings.monitors.ranking, ranking)
        XCTAssertEqual(settings.toExport().monitorRanking, ranking)

        settings.applyExport(.defaults())

        XCTAssertTrue(settings.monitors.ranking.isEmpty)
        XCTAssertNil(try SettingsLuauFixture.fields(settings.toExport())["monitors"])
    }

    func testWorkspaceHomesFollowRankingAcrossReorderDisconnectAndReconnect() throws {
        let settings = makeSettings()
        let monitors = makeMonitors()
        settings.monitors.ranking = monitors.reversed().map(OutputId.init(from:))
        settings.workspaces.configurations = [
            WorkspaceConfiguration(name: "1", monitorAssignment: .main, layoutType: .niri),
            WorkspaceConfiguration(name: "2", monitorAssignment: .secondary, layoutType: .niri),
            WorkspaceConfiguration(name: "3", monitorAssignment: .tertiary, layoutType: .niri),
            WorkspaceConfiguration(
                name: "4",
                monitorAssignment: .specificDisplay(OutputId(from: monitors[0])),
                layoutType: .niri
            )
        ]
        let manager = WorkspaceManager(settings: settings)
        manager.applyMonitorConfigurationChange(monitors)
        manager.applySettings()
        let workspaces = try (1 ... 4).map { try XCTUnwrap(manager.workspaceId(named: String($0))) }

        XCTAssertEqual(
            workspaces.map { manager.homeMonitorId(for: $0) },
            [monitors[2].id, monitors[1].id, monitors[0].id, monitors[0].id]
        )

        manager.applyMonitorConfigurationChange(Array(monitors.prefix(2)))

        XCTAssertEqual(
            workspaces.map { manager.homeMonitorId(for: $0) },
            [monitors[1].id, monitors[0].id, nil, monitors[0].id]
        )

        manager.applyMonitorConfigurationChange(monitors)

        XCTAssertEqual(
            workspaces.map { manager.homeMonitorId(for: $0) },
            [monitors[2].id, monitors[1].id, monitors[0].id, monitors[0].id]
        )

        settings.monitors.ranking = monitors.map(OutputId.init(from:))
        manager.applySettings()

        XCTAssertEqual(
            workspaces.map { manager.homeMonitorId(for: $0) },
            [monitors[0].id, monitors[1].id, monitors[2].id, monitors[0].id]
        )
    }

    func testRuntimeMonitorOverrideTakesPrecedenceOverRankedHome() throws {
        let settings = makeSettings()
        let monitors = makeMonitors()
        settings.monitors.ranking = monitors.reversed().map(OutputId.init(from:))
        settings.workspaces.configurations = [
            WorkspaceConfiguration(name: "1", monitorAssignment: .main, layoutType: .niri)
        ]
        let manager = WorkspaceManager(settings: settings)
        manager.applyMonitorConfigurationChange(monitors)
        manager.applySettings()
        let workspace = try XCTUnwrap(manager.workspaceId(named: "1"))

        XCTAssertEqual(manager.moveWorkspaceToMonitor(workspace, to: monitors[0].id, force: true).status, .executed)
        XCTAssertNotNil(manager.descriptor(for: workspace)?.runtimeMonitorOverride)
        XCTAssertEqual(manager.homeMonitorId(for: workspace), monitors[2].id)
        XCTAssertEqual(manager.effectiveMonitor(for: workspace)?.id, monitors[0].id)
    }

    func testRoleHomesFollowMainDisplayChanges() throws {
        let settings = makeSettings()
        settings.workspaces.configurations = [
            WorkspaceConfiguration(name: "1", monitorAssignment: .main, layoutType: .niri),
            WorkspaceConfiguration(name: "2", monitorAssignment: .secondary, layoutType: .niri)
        ]
        let manager = WorkspaceManager(settings: settings)
        let left = makeMonitor(index: 0, x: 0, isMain: true)
        let right = makeMonitor(index: 1, x: 600, isMain: false)
        manager.applyMonitorConfigurationChange([left, right])
        manager.applySettings()
        let workspaces = try ["1", "2"].map { try XCTUnwrap(manager.workspaceId(named: $0)) }

        func assertHomes(_ monitors: [Monitor], main: Monitor.ID, secondary: Monitor.ID?, line: UInt = #line) {
            manager.applyMonitorConfigurationChange(monitors)
            XCTAssertEqual(workspaces.map { manager.homeMonitorId(for: $0) }, [main, secondary], line: line)
            let grouping = secondary.map { [main: [workspaces[0]], $0: [workspaces[1]]] } ?? [main: workspaces]
            XCTAssertEqual(manager.workspaceIdsByMonitor(), grouping, line: line)
        }

        assertHomes([left, right], main: left.id, secondary: right.id)
        assertHomes(
            [makeMonitor(index: 0, x: -600, isMain: false), makeMonitor(index: 1, x: 0, isMain: true)],
            main: right.id,
            secondary: left.id
        )
        assertHomes([makeMonitor(index: 0, x: 0, isMain: true)], main: left.id, secondary: nil)
        assertHomes(
            [makeMonitor(index: 0, x: -600, isMain: false), makeMonitor(index: 1, x: 0, isMain: true)],
            main: right.id,
            secondary: left.id
        )
        assertHomes(
            [makeMonitor(index: 0, x: -600, isMain: true), makeMonitor(index: 1, x: 0, isMain: false)],
            main: left.id,
            secondary: right.id
        )
    }

    func testMonitorSetupCoverageUsesRankedRoles() {
        let monitors = makeMonitors()
        var draft = MonitorSetupDraft(
            monitors: monitors,
            routingMode: .macOS,
            arrangements: [],
            mouseWarpEnabled: false,
            workspaceConfigurations: [
                WorkspaceConfiguration(name: "1", monitorAssignment: .main, layoutType: .niri),
                WorkspaceConfiguration(name: "2", monitorAssignment: .tertiary, layoutType: .niri)
            ],
            monitorRanking: [OutputId(from: monitors[1]), OutputId(from: monitors[2]), OutputId(from: monitors[0])]
        )

        XCTAssertEqual(draft.uncoveredMonitors(in: monitors).map(\.id), [monitors[2].id])
        XCTAssertFalse(draft.hasWorkspaceCoverage(in: monitors))

        draft.addWorkspace(for: monitors[2], in: monitors)

        XCTAssertTrue(draft.hasWorkspaceCoverage(in: monitors))
    }

    func testMonitorSetupCoverageFollowsARankingChangedWhileItIsOpen() {
        let monitors = (0 ..< 4).map { makeMonitor(index: $0, x: CGFloat($0 * 600)) }
        let ranking = monitors.map(OutputId.init(from:))
        let saved = monitors.prefix(3).enumerated().map { index, monitor in
            WorkspaceConfiguration(
                name: String(index + 1),
                monitorAssignment: .specificDisplay(OutputId(from: monitor)),
                layoutType: .niri
            )
        }
        var draft = MonitorSetupDraft(
            monitors: monitors,
            routingMode: .macOS,
            arrangements: [],
            mouseWarpEnabled: false,
            workspaceConfigurations: saved,
            monitorRanking: ranking
        )
        draft.addWorkspace(for: monitors[3], in: monitors)
        XCTAssertEqual(draft.workspaceConfigurations.last?.monitorAssignment, .rank(4))
        XCTAssertTrue(draft.hasWorkspaceCoverage(in: monitors))
        XCTAssertFalse(draft.adoptSaved(ranking: ranking, workspaceConfigurations: saved))

        let swapped = [ranking[3], ranking[1], ranking[2], ranking[0]]
        XCTAssertTrue(draft.adoptSaved(ranking: swapped, workspaceConfigurations: saved))

        XCTAssertEqual(draft.uncoveredMonitors(in: monitors).map(\.id), [monitors[3].id])
        XCTAssertFalse(draft.hasWorkspaceCoverage(in: monitors))
    }

    func testMonitorSetupTakesOverWorkspacesSavedWhileItIsOpen() {
        let monitors = makeMonitors()
        let saved = [
            WorkspaceConfiguration(name: "1", monitorAssignment: .main, layoutType: .niri),
            WorkspaceConfiguration(name: "2", monitorAssignment: .secondary, layoutType: .niri)
        ]
        let added = WorkspaceConfiguration(name: "3", monitorAssignment: .tertiary, layoutType: .niri)
        for isEdited in [false, true] {
            var draft = MonitorSetupDraft(
                monitors: monitors, routingMode: .macOS, arrangements: [], mouseWarpEnabled: false,
                workspaceConfigurations: saved
            )
            if isEdited { draft.addWorkspace(for: monitors[2], in: monitors) }

            XCTAssertTrue(draft.adoptSaved(ranking: [], workspaceConfigurations: saved + [added]))
            XCTAssertEqual(draft.workspaceConfigurations, saved + [added])
            XCTAssertFalse(draft.adoptSaved(ranking: [], workspaceConfigurations: saved + [added]))

            draft.addWorkspace(for: monitors[2], in: monitors)
            let finished = draft.workspaceConfigurations
            XCTAssertFalse(draft.adoptSaved(ranking: [], workspaceConfigurations: finished))
            XCTAssertEqual(draft.workspaceConfigurations, finished)
        }
    }

    func testMonitorSetupNoticesASavedDisplayNameWithTheSameUUID() {
        let id = UUID(), uuid = UUID().uuidString
        func saved(_ name: String) -> [WorkspaceConfiguration] {
            [WorkspaceConfiguration(
                id: id, name: "1", monitorAssignment: .specificDisplay(OutputId(displayUUID: uuid, name: name))
            )]
        }
        var draft = MonitorSetupDraft(
            monitors: makeMonitors(), routingMode: .macOS, arrangements: [], mouseWarpEnabled: false,
            workspaceConfigurations: saved("Old")
        )
        XCTAssertEqual(saved("Old"), saved("New"))
        XCTAssertTrue(draft.adoptSaved(ranking: [], workspaceConfigurations: saved("New")))
        XCTAssertFalse(draft.adoptSaved(ranking: [], workspaceConfigurations: saved("New")))
    }

    private func makeMonitors() -> [Monitor] {
        (0 ..< 3).map { makeMonitor(index: $0, x: CGFloat($0 * 600)) }
    }

    private func makeMonitor(index: Int, x: CGFloat, isMain: Bool? = nil) -> Monitor {
        let displayId = CGDirectDisplayID(960_001 + index)
        let frame = CGRect(x: x, y: 0, width: 600, height: 400)
        return Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Display \(index)",
            isMain: isMain
        )
    }

    private func makeSettings() -> SettingsStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMMonitorRankingTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: root)
        }
        return SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config"),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(directory: root.appendingPathComponent("state"), deferSaves: false),
            autosaveEnabled: false
        )
    }
}
