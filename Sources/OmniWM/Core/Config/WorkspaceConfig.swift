// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

enum LayoutType: String, Codable, CaseIterable, Identifiable {
    case defaultLayout = "default"
    case niri
    case dwindle

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .defaultLayout: "Default"
        case .niri: "Niri (Scrolling)"
        case .dwindle: "Dwindle (BSP)"
        }
    }
}

enum MonitorAssignment: Equatable, Hashable {
    case main
    case secondary
    case tertiary
    case rank(Int)
    case specificDisplay(OutputId)

    var displayName: String {
        switch self {
        case .main: "Main"
        case .secondary: "Secondary"
        case .tertiary: "Tertiary"
        case let .rank(rank): MonitorRanking.roleName(forRank: rank - 1)
        case let .specificDisplay(output): output.name
        }
    }

    func toMonitorDescription() -> MonitorDescription {
        switch self {
        case .main: return .main
        case .secondary: return .secondary
        case .tertiary: return .tertiary
        case let .rank(rank): return .rank(rank)
        case let .specificDisplay(output): return .output(output)
        }
    }
}

extension MonitorAssignment: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, output, rank
    }

    private enum AssignmentType: String, Codable, CaseIterable {
        case main, secondary, tertiary, rank, specificDisplay
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(AssignmentType.self, forKey: .type)
        switch type {
        case .main: self = .main
        case .secondary: self = .secondary
        case .tertiary: self = .tertiary
        case .rank:
            let rank = try container.decode(Int.self, forKey: .rank)
            guard MonitorRanking.assignableRanks.contains(rank) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .rank,
                    in: container,
                    debugDescription: "Expected a rank from \(MonitorRanking.assignableRanks.lowerBound) to \(MonitorRanking.assignableRanks.upperBound). For the first three ranks, use type \"main\", \"secondary\" or \"tertiary\"."
                )
            }
            self = .rank(rank)
        case .specificDisplay:
            let output = try container.decode(OutputId.self, forKey: .output)
            self = .specificDisplay(output)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .main:
            try container.encode(AssignmentType.main, forKey: .type)
        case .secondary:
            try container.encode(AssignmentType.secondary, forKey: .type)
        case .tertiary:
            try container.encode(AssignmentType.tertiary, forKey: .type)
        case let .rank(rank):
            try container.encode(AssignmentType.rank, forKey: .type)
            try container.encode(rank, forKey: .rank)
        case let .specificDisplay(output):
            try container.encode(AssignmentType.specificDisplay, forKey: .type)
            try container.encode(output, forKey: .output)
        }
    }
}

struct WorkspaceConfiguration: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var displayName: String?
    var monitorAssignment: MonitorAssignment
    var layoutType: LayoutType

    var effectiveDisplayName: String {
        displayName.flatMap { $0.isEmpty ? nil : $0 } ?? name
    }

    init(
        id: UUID = UUID(),
        name: String,
        displayName: String? = nil,
        monitorAssignment: MonitorAssignment = .main,
        layoutType: LayoutType = .defaultLayout
    ) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.monitorAssignment = monitorAssignment
        self.layoutType = layoutType
    }

    func with(layoutType: LayoutType) -> WorkspaceConfiguration {
        var copy = self
        copy.layoutType = layoutType
        return copy
    }

    var sortOrder: Int {
        WorkspaceIDPolicy.workspaceNumber(from: name) ?? .max
    }
}

extension MonitorAssignment: SettingsWireVariants {
    static var settingsWireVariants: [SettingsWireVariant] {
        AssignmentType.allCases.map { type in
            var fields: [String: SettingsLuauValue] = [CodingKeys.type.stringValue: .string(type.rawValue)]
            if type == .rank {
                fields[CodingKeys.rank.stringValue] = .integer(Int64(MonitorRanking.assignableRanks.lowerBound))
            }
            return .sample(.record(fields))
        }
    }
}
