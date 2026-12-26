// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class MonitorDisplayRankTests: XCTestCase {
    private let roles: [MonitorAssignment] = [.main, .secondary, .tertiary] + (4 ... 8).map { .rank($0) }

    func testEveryRankResolvesToItsRankedDisplay() {
        let displays = (1 ... 8).map { makeMonitor($0) }
        let ranking = displays.reversed().map(OutputId.init(from:))

        XCTAssertEqual(resolve(roles, displays, ranking), [8, 7, 6, 5, 4, 3, 2, 1])
        for count in 1 ... 8 {
            let connected = Array(displays.suffix(count))
            let expected = connected.reversed().map { Optional($0.displayId) }
            XCTAssertEqual(resolve(roles, connected, ranking), expected + Array(repeating: nil, count: 8 - count))
        }
    }

    func testRanksOutsideTheAssignableRangeResolveToNoDisplay() {
        let displays = (1 ... 9).map { makeMonitor($0) }

        for rank in [-1, 0, 9, 10] {
            XCTAssertNil(MonitorDescription.rank(rank).resolveMonitor(sortedMonitors: displays), "\(rank)")
        }
    }

    func testRanksWithoutARankingFollowMainThenArrangementOrder() {
        let displays = (1 ... 5).map { makeMonitor($0, isMain: $0 == 3) }

        XCTAssertEqual(resolve(roles, displays, []), [3, 1, 2, 4, 5, nil, nil, nil])
    }

    func testRanksSkipMissingDuplicateStaleAndAmbiguousEntries() {
        let twins = [makeMonitor(1, name: "Twin"), makeMonitor(2, name: "Twin")]
        let displays = twins + [
            makeMonitor(3, name: "Unique Panel"), makeMonitor(4, isMain: true), makeMonitor(5), makeMonitor(6)
        ]
        let ranking = [
            OutputId(from: makeMonitor(20)),
            OutputId(name: "unique panel"),
            OutputId(from: displays[2]),
            OutputId(name: "Twin"),
            OutputId(displayUUID: uuid(99), name: "Display 5"),
            OutputId(from: twins[1]),
            OutputId(from: twins[1]),
            OutputId(from: displays[5]),
            OutputId(name: "Not Connected")
        ]

        XCTAssertEqual(resolve(roles, displays, ranking), [3, 2, 6, 4, 1, 5, nil, nil])
    }

    func testRankAssignmentsRoundTripThroughLuau() throws {
        for rank in 4 ... 8 {
            var export = SettingsExport.defaults()
            export.workspaceConfigurations[8].monitorAssignment = .rank(rank)

            let source = try SettingsLuauDocument.initialSource(export)
            let decoded = try SettingsLuauFixture.decode(source)

            XCTAssertEqual(decoded, export)
            XCTAssertEqual(try SettingsLuauDocument.initialSource(decoded), source)
            XCTAssertEqual(
                try SettingsLuauValue.encoding(MonitorAssignment.rank(rank)),
                .record(["type": .string("rank"), "rank": .integer(Int64(rank))])
            )
            XCTAssertEqual(MonitorAssignment.rank(rank).toMonitorDescription(), .rank(rank))
            XCTAssertEqual(MonitorAssignment.rank(rank).displayName, "Rank \(rank)")
        }
    }

    func testEditingAnExistingFileToARankAndBackRestoresItsBytes() throws {
        let original = try SettingsLuauDocument.initialSource(.defaults())
        let export = try SettingsLuauFixture.decode(original)
        var ranked = export
        ranked.workspaceConfigurations[8].monitorAssignment = .rank(4)

        let edited = try SettingsLuauFixture.editing(original, to: ranked)

        XCTAssertEqual(try SettingsLuauFixture.decode(edited), ranked)
        XCTAssertEqual(try SettingsLuauFixture.editing(edited, to: export), original)
    }

    func testHandWrittenRankSurvivesChangingTheTabRailPosition() throws {
        let directory = TestTemporaryDirectory.make(prefix: "OmniWMRankAndTabRailTests")
        func open() -> SettingsStore {
            SettingsStore(
                persistence: SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false),
                runtimeState: RuntimeStateStore(directory: directory, deferSaves: false)
            )
        }
        let source = """
        return {
          workspaces = {
            { id = '\(uuid(1))', name = '1', monitorAssignment = { type = "rank", rank = 4 }, layoutType = 'niri' },
          },
        }
        """
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(source.utf8).write(to: directory.appendingPathComponent(SettingsFilePersistence.fileName))

        let settings = open()
        XCTAssertNil(settings.configNotice)
        XCTAssertEqual(settings.workspaces.configurations.map(\.monitorAssignment), [.rank(4)])
        XCTAssertEqual(settings.tabRailPosition, .left)

        settings.tabRailPosition = .top
        settings.flushNow()

        let reopened = open()
        XCTAssertNil(reopened.configNotice)
        XCTAssertEqual(reopened.workspaces.configurations.map(\.monitorAssignment), [.rank(4)])
        XCTAssertEqual(reopened.tabRailPosition, .top)
    }

    func testOutOfRangeRanksNameTheRoleTypes() {
        for rank in ["-1", "0", "1", "2", "3", "9", "1000"] {
            XCTAssertThrowsError(try decodeAssignment("{ type = 'rank', rank = \(rank) }"), rank) { error in
                let message = String(describing: (error as? SettingsLuauError)?.message)
                for text in ["monitorAssignment.rank", "4 to 8", "main", "secondary", "tertiary"] {
                    XCTAssertTrue(message.contains(text), message)
                }
            }
        }
    }

    func testMalformedRanksAreRejectedAtTheRankField() {
        for table in [
            "{ type = 'rank', rank = 4.5 }",
            "{ type = 'rank', rank = '4' }",
            "{ type = 'rank', rank = true }",
            "{ type = 'rank' }"
        ] {
            XCTAssertThrowsError(try decodeAssignment(table), table) { error in
                let message = String(describing: (error as? SettingsLuauError)?.message)
                XCTAssertTrue(message.contains("monitorAssignment.rank"), message)
            }
        }
        XCTAssertEqual(try decodeAssignment("{ type = 'rank', rank = 4 }"), .rank(4))
    }

    func testExistingAssignmentsKeepTheirWireFormAndBytes() throws {
        let output = OutputId(displayUUID: uuid(1), name: "Panel")
        let forms: [(MonitorAssignment, SettingsLuauValue)] = [
            (.main, .record(["type": .string("main")])),
            (.secondary, .record(["type": .string("secondary")])),
            (.tertiary, .record(["type": .string("tertiary")])),
            (.specificDisplay(output), .record([
                "type": .string("specificDisplay"),
                "output": .record(["displayUUID": .string(uuid(1)), "name": .string("Panel")])
            ]))
        ]
        var export = SettingsExport.defaults()
        for (index, form) in forms.enumerated() {
            XCTAssertEqual(try SettingsLuauValue.encoding(form.0), form.1)
            export.workspaceConfigurations[index].monitorAssignment = form.0
        }
        let source = try SettingsLuauDocument.initialSource(export)
        let decoded = try SettingsLuauFixture.decode(source)

        XCTAssertEqual(decoded, export)
        XCTAssertEqual(try SettingsLuauFixture.editing(source, to: decoded), source)
        XCTAssertEqual(try SettingsLuauDocument.initialSource(decoded), source)
    }

    func testExistingRolesKeepTheirDisplaysForEveryConnectedSubset() {
        let displays = (1 ... 5).map { makeMonitor($0, isMain: $0 == 2) }
        let rankings = [
            [],
            [5, 3, 1].map { OutputId(from: displays[$0 - 1]) },
            [4, 4, 2, 5, 1, 3].map { OutputId(from: displays[$0 - 1]) }
        ]
        for mask in 0 ..< 32 {
            let connected = displays.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
            for (index, order) in [[2, 1, 3, 4, 5], [5, 3, 1, 2, 4], [4, 2, 5, 1, 3]].enumerated() {
                var expected = order.filter { id in connected.contains { $0.displayId == id } }
                    .map { Optional(CGDirectDisplayID($0)) }
                if index != 2, !connected.contains(where: \.isMain) {
                    expected = (index == 0 ? [1, 3, 4, 5] : [5, 3, 1, 4])
                        .filter { id in connected.contains { $0.displayId == id } }
                        .map { Optional(CGDirectDisplayID($0)) }
                }
                expected += Array(repeating: nil, count: 3)
                XCTAssertEqual(
                    resolve(Array(roles.prefix(3)), connected, rankings[index]),
                    Array(expected.prefix(3)),
                    "displays \(mask), ranking \(index)"
                )
            }
        }
    }

    func testFourRankedDisplaysEachGetAWorkspaceThroughEveryDisconnectAndReconnect() throws {
        let displays = [3, 1, 4, 2].map { makeMonitor($0) }
        let desk = try makeDesk(roles: 4, ranking: displays.map(OutputId.init(from:)))
        let homes = displays.map { Optional($0.id) }

        desk.connect(displays)
        XCTAssertEqual(desk.homes(), homes)
        XCTAssertEqual(desk.manager.workspaceIdsByMonitor(), desk.grouping(homes))

        for index in displays.indices {
            var remaining = displays
            remaining.remove(at: index)
            desk.connect(remaining)
            XCTAssertEqual(desk.homes(), remaining.map(\.id) + [nil], "display \(index)")
            XCTAssertEqual(
                Set(desk.manager.workspaceIdsByMonitor().keys),
                Set(remaining.map(\.id)),
                "display \(index)"
            )

            desk.connect(displays)
            XCTAssertEqual(desk.homes(), homes, "display \(index)")
            XCTAssertEqual(desk.manager.workspaceIdsByMonitor(), desk.grouping(homes), "display \(index)")
        }
    }

    func testRankWithoutADisplayUsesTheNearestConnectedDisplay() throws {
        let displays = (1 ... 4).map { makeMonitor($0) }
        let desk = try makeDesk(roles: 4, ranking: displays.map(OutputId.init(from:)))
        desk.connect(displays)
        XCTAssertEqual(desk.manager.effectiveMonitor(for: desk.workspaces[3])?.id, displays[3].id)

        desk.connect(Array(displays.prefix(3)))

        XCTAssertNil(desk.manager.homeMonitorId(for: desk.workspaces[3]))
        XCTAssertEqual(desk.manager.effectiveMonitor(for: desk.workspaces[3])?.id, displays[2].id)
    }

    func testOneRankingServesHomeAndTravelSets() throws {
        let home = (1 ... 4).map { makeMonitor($0) }
        let builtIn = makeMonitor(5)
        let travel = [builtIn] + (6 ... 8).map { makeMonitor($0) }
        let ranking = (home + travel).map(OutputId.init(from:))
        let desk = try makeDesk(roles: 5, ranking: ranking)
        let homeAssignments = home.map { Optional($0.id) } + [nil]

        for _ in 0 ..< 2 {
            desk.connect(home)
            XCTAssertEqual(desk.homes(), homeAssignments)
            desk.connect([builtIn])
            XCTAssertEqual(desk.homes(), [builtIn.id, nil, nil, nil, nil])
            XCTAssertEqual(desk.manager.workspaceIdsByMonitor(), [builtIn.id: desk.workspaces])
            desk.connect(Array(travel.prefix(3)))
            XCTAssertEqual(desk.homes(), travel.prefix(3).map(\.id) + [nil, nil])
            desk.connect(travel)
            XCTAssertEqual(desk.homes(), travel.map(\.id) + [nil])
            desk.connect([builtIn])
        }
        desk.connect(home)
        XCTAssertEqual(desk.homes(), homeAssignments)
        XCTAssertEqual(desk.settings.monitors.ranking, ranking)
    }

    func testFiveDisplayDeskUsesRankFiveForTheBuiltInDisplay() throws {
        let displays = (1 ... 5).map { makeMonitor($0, isMain: $0 == 5) }
        let desk = try makeDesk(
            roles: 5,
            ranking: (displays + (6 ... 8).map { makeMonitor($0) }).map(OutputId.init(from:))
        )
        let homes = displays.map { Optional($0.id) }
        desk.connect(displays)

        XCTAssertEqual(desk.homes(), homes)
        XCTAssertEqual(desk.manager.workspaceIdsByMonitor(), desk.grouping(homes))

        desk.connect(Array(displays.prefix(4)))
        XCTAssertEqual(desk.homes(), homes.prefix(4) + [nil])

        desk.connect(displays)
        XCTAssertEqual(desk.homes(), homes)
        XCTAssertEqual(desk.manager.workspaceIdsByMonitor(), desk.grouping(homes))
    }

    func testSetupAssistantRanksFourthAndLaterUncoveredDisplays() {
        let displays = (1 ... 9).map { makeMonitor($0) }
        let ranking = displays.reversed().map(OutputId.init(from:))
        for (display, expected) in [
            (displays[8], MonitorAssignment.specificDisplay(OutputId(from: displays[8]))),
            (displays[6], .specificDisplay(OutputId(from: displays[6]))),
            (displays[5], .rank(4)),
            (displays[1], .rank(8)),
            (displays[0], .specificDisplay(OutputId(from: displays[0])))
        ] {
            var draft = makeDraft(displays, ranking: ranking)
            draft.addWorkspace(for: display, in: displays.reversed())

            XCTAssertEqual(draft.workspaceConfigurations.map(\.monitorAssignment), [expected])
            XCTAssertFalse(draft.uncoveredMonitors(in: displays).contains { $0.id == display.id })
        }

        var unranked = makeDraft(displays, ranking: [])
        unranked.addWorkspace(for: displays[3], in: displays)
        XCTAssertEqual(unranked.workspaceConfigurations.map(\.monitorAssignment), [.rank(4)])
    }

    func testHomePickerOffersRanksForRankedOrConnectedDisplaysAndKeepsTheSavedRank() {
        let cases: [(MonitorAssignment, ranked: Int, connected: Int, [Int])] = [
            (.main, 0, 1, []),
            (.main, 3, 3, []),
            (.main, 0, 4, [4]),
            (.main, 5, 2, [4, 5]),
            (.main, 8, 4, [4, 5, 6, 7, 8]),
            (.main, 12, 1, [4, 5, 6, 7, 8]),
            (.rank(6), 0, 1, [6]),
            (.rank(6), 4, 1, [4, 6]),
            (.rank(4), 4, 1, [4])
        ]
        for (assignment, ranked, connected, expected) in cases {
            let home = WorkspaceHomeSelection(assignment, monitors: [])
            XCTAssertEqual(home.offeredRanks(rankedCount: ranked, connectedCount: connected), expected)
        }
        XCTAssertEqual(WorkspaceHomeSelection(.rank(4), monitors: []).displayName(labels: [:]), "Rank 4")
    }

    private struct Desk {
        let settings: SettingsStore
        let manager: WorkspaceManager
        let workspaces: [WorkspaceDescriptor.ID]

        @MainActor
        func connect(_ monitors: [Monitor]) {
            manager.applyMonitorConfigurationChange(monitors)
        }

        @MainActor
        func homes() -> [Monitor.ID?] {
            workspaces.map { manager.homeMonitorId(for: $0) }
        }

        func grouping(_ homes: [Monitor.ID?]) -> [Monitor.ID: [WorkspaceDescriptor.ID]] {
            var result: [Monitor.ID: [WorkspaceDescriptor.ID]] = [:]
            for (workspace, home) in zip(workspaces, homes) {
                if let home { result[home, default: []].append(workspace) }
            }
            return result
        }
    }

    private func makeDesk(roles count: Int, ranking: [OutputId]) throws -> Desk {
        let settings = makeSettings()
        settings.monitors.ranking = ranking
        settings.workspaces.configurations = roles.prefix(count).enumerated().map { index, role in
            WorkspaceConfiguration(name: String(index + 1), monitorAssignment: role, layoutType: .niri)
        }
        let manager = WorkspaceManager(settings: settings)
        manager.applySettings()
        let workspaces = try (1 ... count).map { try XCTUnwrap(manager.workspaceId(named: String($0))) }
        return Desk(settings: settings, manager: manager, workspaces: workspaces)
    }

    private func makeDraft(_ monitors: [Monitor], ranking: [OutputId]) -> MonitorSetupDraft {
        MonitorSetupDraft(
            monitors: monitors,
            routingMode: .macOS,
            arrangements: [],
            mouseWarpEnabled: false,
            workspaceConfigurations: [],
            monitorRanking: ranking
        )
    }

    private func resolve(
        _ assignments: [MonitorAssignment], _ monitors: [Monitor], _ ranking: [OutputId]
    ) -> [CGDirectDisplayID?] {
        let sorted = Monitor.sortedByPosition(monitors)
        return assignments.map {
            $0.toMonitorDescription().resolveMonitor(sortedMonitors: sorted, ranking: ranking)?.displayId
        }
    }

    private func decodeAssignment(_ table: String) throws -> MonitorAssignment {
        let source = "return { workspaces = { { id = '\(uuid(1))', name = '1', "
            + "monitorAssignment = \(table), layoutType = 'default' } } }"
        return try SettingsLuauFixture.decode(Data(source.utf8)).workspaceConfigurations[0].monitorAssignment
    }

    private func makeMonitor(_ index: Int, name: String? = nil, isMain: Bool = false) -> Monitor {
        let displayId = CGDirectDisplayID(index)
        let frame = CGRect(x: CGFloat(index * 600), y: 0, width: 600, height: 400)
        return Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: name ?? "Display \(index)",
            displayUUID: uuid(index),
            isMain: isMain
        )
    }

    private func uuid(_ index: Int) -> String {
        String(format: "00000000-0000-4000-8000-%012d", index)
    }

    private func makeSettings() -> SettingsStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMMonitorDisplayRankTests-\(UUID().uuidString)", isDirectory: true)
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
