import Foundation

/// A value for every setting.
public struct Settings: Equatable, Sendable {
    /// What is wrong with a settings file. Each line names one mistake and what is accepted.
    public struct Mistakes: Error, Equatable {
        public let lines: [String]
    }

    /// The programs that report results.
    public enum Tool: Sendable { case parktest, check, many }

    private var values: [Setting: Double] = [:]

    /// The defaults.
    public init() {}

    /// The defaults with the changes in this text, or every mistake in it.
    public init(json: Data) throws(Mistakes) {
        let example = "Example: { \"\(Setting.parkingDisplayMissingAfterSleep.rawValue)\": 30 }"
        // JSONSerialization would also read UTF-16, but `names` does not.
        guard !json.contains(0), String(validating: json, as: UTF8.self) != nil else {
            throw Mistakes(lines: ["the file must be UTF-8 text. \(example)"])
        }
        let content: Any
        do { content = try JSONSerialization.jsonObject(with: json, options: .fragmentsAllowed) } catch {
            let reason = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            throw Mistakes(lines: ["the file must be JSON. \(reason ?? "macOS could not read it.") \(example)"])
        }
        guard let object = content as? NSDictionary else {
            throw Mistakes(lines: ["the file must have names and numbers in braces. \(example)"])
        }

        var lines: [String] = []
        var seen: Set<String> = []
        var wrong: Set<Setting> = []
        for name in Self.names(in: Array(json)) {
            let setting = Setting(rawValue: name)
            guard seen.insert(name).inserted else {
                lines.append("\(name.debugDescription) must be given only once")
                if let setting { wrong.insert(setting) }
                continue
            }
            guard let setting else {
                lines.append(
                    "\(name.debugDescription) is not a setting. The name must be one that parktest settings lists")
                continue
            }
            let value = Self.number(object[name])
            if let value, setting.accepts(value) {
                values[setting] = value == setting.definition.standard ? nil : value
            } else {
                wrong.insert(setting)
                lines.append(
                    "\(name) must be \(setting.acceptedText)"
                        + (value.map { ", not \(OmniSpaceParkSettings.number($0))" } ?? ", without quotation marks"))
            }
        }
        // A wrong value says nothing about the others.
        lines += Rule.all.filter { $0.settings.isDisjoint(with: wrong) }.compactMap { $0.mistake(in: self) }
        if !lines.isEmpty { throw Mistakes(lines: lines) }
    }

    public subscript(setting: Setting) -> Double { values[setting] ?? setting.definition.standard }
    public func time(_ setting: Setting) -> Duration { Duration(inSeconds: self[setting]) }
    /// For a setting that is a whole number.
    public func count(_ setting: Setting) -> Int { Int(self[setting]) }
    public func text(_ setting: Setting) -> String { setting.text(self[setting]) }

    func isChanged(_ setting: Setting) -> Bool { values[setting] != nil }

    /// For the results of a tool. Empty if it used the defaults.
    public func changes(for tool: Tool, except replaced: Set<Setting> = []) -> [String] {
        let changed = Setting.allCases.filter { isChanged($0) && $0.isUsed(by: tool) && !replaced.contains($0) }
        guard !changed.isEmpty else { return [] }
        return ["Changed settings:"] + changed.map { "  \($0.rawValue): \(text($0)), default \($0.standardText)" }
    }

    // MARK: Passing them on

    static let environmentName = "OMNIPARK_SETTINGS"

    /// For every program that a tool starts, so that it uses the same settings, even if the file was changed
    /// meanwhile. `SettingsFile.fromStarter` reads them.
    public var environment: [String: String] {
        let changed = Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) })
        var environment = ProcessInfo.processInfo.environment
        environment[Self.environmentName] = (try? JSONEncoder().encode(changed)).map { String(decoding: $0, as: UTF8.self) }
        return environment
    }

    // MARK: Reading JSON

    /// Nil for `true`, which Foundation also takes for a number.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }

    /// Every name in the outer braces, in order. Foundation keeps only one of two equal names, and does
    /// not say so. The text is known to be JSON, but a mistake here must not end a rescue either.
    private static func names(in json: [UInt8]) -> [String] {
        var names: [String] = []
        var depth = 0
        var latest: ArraySlice<UInt8> = []
        var index = 0
        while index < json.count {
            switch json[index] {
            case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
            case UInt8(ascii: ":") where depth == 1:
                let name = try? JSONSerialization.jsonObject(with: Data(latest), options: .fragmentsAllowed)
                names.append(name as? String ?? String(decoding: latest, as: UTF8.self))
            case UInt8(ascii: "\""):
                let start = index
                index += 1
                while index < json.count, json[index] != UInt8(ascii: "\"") {
                    index += json[index] == UInt8(ascii: "\\") ? 2 : 1
                }
                latest = json[start..<min(index + 1, json.count)]
            default: break
            }
            index += 1
        }
        return names
    }
}

extension Setting {
    /// `ospark-check rescue` runs `gather-windows` and two of the test applications, `parktest` the other two.
    /// `ospark-check many` runs `gather-windows`, `parktest apps` and one of them.
    func isUsed(by tool: Settings.Tool) -> Bool {
        switch self {
        case .testAppsPauseBetweenLooks, .testAppsEqualLooks, .testAppsMostLooks,
            .testAppsPauseBetweenParentChecks, .testAppsLongestRun:
            true
        case .testAppsPauseBeforeFightingBack: tool == .parktest
        case .checkManyWindowsOpen, .checkManyWindowsMove, .checkParktestTime, .checkParktestStops, .checkMemoryAnswer:
            tool == .many
        case .checkTimeFrozen, .checkTestWindowOpens, .checkWindowLeavesView, .checkFullscreenCloses,
            .testAppsStateChanges, .testAppsPauseBeforeFreezing, .testAppsPauseWhileFrozen:
            tool == .check
        case .parkingSelfMoves, .parkingFightTime, .parkingFightMoves, .parkingTestAppOpens, .parkingTestAppQuits, .parkingTestAppCloses,
            .parkingTestAppRests, .parkingTestAppLastOutput, .parkingOwnWindowsAppear, .parkingPauseBetweenTrialLooks:
            tool == .parktest
        default: tool == .many || (group == "parking") == (tool == .parktest)
        }
    }
}
