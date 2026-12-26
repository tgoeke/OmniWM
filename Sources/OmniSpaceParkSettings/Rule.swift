/// Settings that depend on each other.
struct Rule: Sendable {
    enum Part: Sendable {
        case time(Setting)
        case twice(Setting)
        /// A number of looks with a pause after each.
        case looks(Setting, Setting)

        var settings: [Setting] {
            switch self {
            case .time(let setting), .twice(let setting): [setting]
            case .looks(let count, let pause): [count, pause]
            }
        }

        var text: String {
            switch self {
            case .time(let setting): setting.rawValue
            case .twice(let setting): "2 x \(setting.rawValue)"
            case .looks(let count, let pause): "\(count.rawValue) x \(pause.rawValue)"
            }
        }

        func value(in settings: Settings) -> Duration {
            switch self {
            case .time(let setting): settings.time(setting)
            case .twice(let setting): settings.time(setting) * 2
            case .looks(let count, let pause): settings.time(pause) * settings.count(count)
            }
        }
    }

    let sum: [Part]
    let limit: Setting
    var mayBeEqual = false

    static let all = [
        Rule(sum: [.time(.parkingSteadyAfterSleep)], limit: .parkingDisplayMissingAfterSleep, mayBeEqual: true),
        // Only one of the two times is waited for. With no time to spare for the last look, even displays that
        // never change would not count as steady.
        Rule(
            sum: [.time(.parkingDisplayMissingAfterSleep), .time(.parkingPauseBetweenLooks)],
            limit: .parkingLongestWaitAfterSleep),
        // Twice for the same reason.
        Rule(sum: [.twice(.parkingDisplaysSettle)], limit: .parkingDisplayAppears, mayBeEqual: true),
        Rule(sum: [.twice(.parkingDisplaysSettle)], limit: .parkingDisplayDisappears, mayBeEqual: true),
        Rule(sum: [.twice(.parkingDisplaysSettle)], limit: .parkingDisplaysGoBack, mayBeEqual: true),
        Rule(sum: [.twice(.parkingDisplaysSettle)], limit: .parkingWindowsReturn, mayBeEqual: true),
        Rule(sum: [.time(.parkingWindowArrives)], limit: .parkingWindowsReturn),
        Rule(sum: [.time(.parkingWindowArrives)], limit: .parkingFightTime),
        Rule(sum: [.time(.testAppsPauseBeforeFightingBack)], limit: .parkingFightTime),
        // Or parktest would miss moves of the fight.
        Rule(sum: [.time(.parkingPauseBetweenTrialLooks)], limit: .testAppsPauseBeforeFightingBack),
        Rule(sum: [.looks(.testAppsMostLooks, .testAppsPauseBetweenLooks)], limit: .parkingTestAppOpens),

        Rule(sum: [.time(.rescueRequest)], limit: .rescueReading),
        // After the slowest reading, the windows of the other applications can still be moved.
        Rule(
            sum: [.time(.rescueReading), .time(.rescueRequest), .time(.rescuePauseBeforeLastLook)],
            limit: .rescueMoving),
        // The same after the slowest window list.
        Rule(
            sum: [.time(.rescueReading), .time(.rescueLastWindowList), .time(.rescuePauseBeforeLastLook)],
            limit: .rescueMoving),
        Rule(sum: [.time(.rescueMoving)], limit: .rescueWhole),
        // Or the run could be ended while it still works, and say wrongly that nothing was moved.
        Rule(sum: [.time(.rescueWhole), .time(.rescueLastWindowList)], limit: .rescueMacOSDoesNotAnswer),
        Rule(sum: [.time(.rescueMacOSDoesNotAnswer)], limit: .checkRescueTime),

        // The application must stay frozen during a dry run and a rescue.
        Rule(
            sum: [.twice(.checkRescueTime), .twice(.checkPauseAfterRescue), .time(.checkWindowComesIntoView)],
            limit: .checkTimeFrozen),
        // A test window changes its state or freezes, never both.
        Rule(
            sum: [.looks(.testAppsMostLooks, .testAppsPauseBetweenLooks), .time(.testAppsStateChanges)],
            limit: .checkTestWindowOpens),
        Rule(
            sum: [.looks(.testAppsMostLooks, .testAppsPauseBetweenLooks), .time(.testAppsPauseBeforeFreezing)],
            limit: .checkTestWindowOpens),
        Rule(sum: [.time(.checkProgramEnds)], limit: .checkStopEnds),
        Rule(sum: [.time(.testAppsPauseBetweenLooks)], limit: .testAppsStateChanges),
        Rule(sum: [.time(.testAppsEqualLooks)], limit: .testAppsMostLooks, mayBeEqual: true),
    ]

    /// Nil if the settings follow the rule.
    func mistake(in settings: Settings) -> String? {
        let total = sum.map { $0.value(in: settings) }.reduce(.zero, +)
        let most = settings.time(limit)
        guard mayBeEqual ? total > most : total >= most else { return nil }
        return "\(sum.map(\.text).joined(separator: " + ")) is \(limit.text(total.inSeconds)), but must be "
            + "\(mayBeEqual ? "at most" : "less than") \(limit.rawValue), which is \(settings.text(limit))"
    }

    var settings: Set<Setting> { Set(sum.flatMap(\.settings) + [limit]) }
}
