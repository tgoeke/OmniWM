/// Every wait and timeout of the tools, and the counts that end a wait. The name is the one in the
/// settings file, and `definition` has the rest.
public enum Setting: String, CaseIterable, Sendable {
    case parkingTimeHidden = "parking.timeHidden"
    case parkingSteadyAfterSleep = "parking.steadyAfterSleep"
    case parkingDisplayMissingAfterSleep = "parking.displayMissingAfterSleep"
    case parkingLongestWaitAfterSleep = "parking.longestWaitAfterSleep"
    case parkingDisplayAppears = "parking.displayAppears"
    case parkingDisplayDisappears = "parking.displayDisappears"
    case parkingDisplaysSettle = "parking.displaysSettle"
    case parkingDisplaysGoBack = "parking.displaysGoBack"
    case parkingRequest = "parking.request"
    case parkingWindowArrives = "parking.windowArrives"
    case parkingWindowsReturn = "parking.windowsReturn"
    case parkingWindowsMoveLate = "parking.windowsMoveLate"
    case parkingSelfMoves = "parking.selfMoves"
    case parkingFightTime = "parking.fightTime"
    case parkingFightMoves = "parking.fightMoves"
    case parkingTestAppOpens = "parking.testAppOpens"
    case parkingTestAppQuits = "parking.testAppQuits"
    case parkingTestAppCloses = "parking.testAppCloses"
    case parkingTestAppRests = "parking.testAppRests"
    case parkingTestAppLastOutput = "parking.testAppLastOutput"
    case parkingOwnWindowsAppear = "parking.ownWindowsAppear"
    case parkingPauseBetweenLooks = "parking.pauseBetweenLooks"
    case parkingPauseBetweenTrialLooks = "parking.pauseBetweenTrialLooks"
    case parkingPauseBetweenReturns = "parking.pauseBetweenReturns"
    case parkingPauseBeforeLastLook = "parking.pauseBeforeLastLook"
    case parkingLog = "parking.log"

    case rescueRequest = "rescue.request"
    case rescueReading = "rescue.reading"
    case rescueMoving = "rescue.moving"
    case rescueWhole = "rescue.whole"
    case rescuePauseBeforeLastLook = "rescue.pauseBeforeLastLook"
    case rescueLastWindowList = "rescue.lastWindowList"
    case rescueMacOSDoesNotAnswer = "rescue.macOSDoesNotAnswer"
    case rescueLog = "rescue.log"

    case checkRescueTime = "check.rescueTime"
    case checkTimeFrozen = "check.timeFrozen"
    case checkTestWindowOpens = "check.testWindowOpens"
    case checkWindowComesIntoView = "check.windowComesIntoView"
    case checkWindowLeavesView = "check.windowLeavesView"
    case checkWindowCloses = "check.windowCloses"
    case checkFullscreenCloses = "check.fullscreenCloses"
    case checkProgramEnds = "check.programEnds"
    case checkLastOutput = "check.lastOutput"
    case checkStopEnds = "check.stopEnds"
    case checkPauseAfterRescue = "check.pauseAfterRescue"
    case checkPauseBetweenLooks = "check.pauseBetweenLooks"
    case checkPauseBetweenWindowLists = "check.pauseBetweenWindowLists"
    case checkManyWindowsOpen = "check.manyWindowsOpen"
    case checkManyWindowsMove = "check.manyWindowsMove"
    case checkParktestTime = "check.parktestTime"
    case checkParktestStops = "check.parktestStops"
    case checkMemoryAnswer = "check.memoryAnswer"

    case testAppsPauseBetweenLooks = "testApps.pauseBetweenLooks"
    case testAppsEqualLooks = "testApps.equalLooks"
    case testAppsMostLooks = "testApps.mostLooks"
    case testAppsStateChanges = "testApps.stateChanges"
    case testAppsPauseBeforeFightingBack = "testApps.pauseBeforeFightingBack"
    case testAppsPauseBeforeFreezing = "testApps.pauseBeforeFreezing"
    case testAppsPauseWhileFrozen = "testApps.pauseWhileFrozen"
    case testAppsPauseBetweenParentChecks = "testApps.pauseBetweenParentChecks"
    case testAppsLongestRun = "testApps.longestRun"

    public enum Unit: Sendable { case seconds, wholeSeconds, count }

    public struct Definition: Sendable {
        /// What the tools use without a settings file.
        public let standard: Double
        public let range: ClosedRange<Double>
        public let unit: Unit
        public let purpose: String

        fileprivate init(_ standard: Double, _ range: ClosedRange<Double>, _ unit: Unit, _ purpose: String) {
            (self.standard, self.range, self.unit, self.purpose) = (standard, range, unit, purpose)
        }
    }

    public var definition: Definition {
        switch self {
        case .parkingTimeHidden:
            Definition(20, 1...3600, "How long own and apps keep windows hidden. The option --hold wins")
        case .parkingSteadyAfterSleep:
            Definition(5, 1...60, "After sleep, how long the displays must be unchanged")
        case .parkingDisplayMissingAfterSleep:
            Definition(15, 1...300, "The same if a display is missing or has moved")
        case .parkingLongestWaitAfterSleep:
            Definition(120, 10...1800, "The longest wait for steady displays after sleep and in restore")
        case .parkingDisplayAppears:
            Definition(10, 1...120, "For the parking display to appear, and for each change of its place")
        case .parkingDisplayDisappears:
            Definition(15, 1...120, "For the parking display to disappear. The first time can be slow")
        case .parkingDisplaysSettle:
            Definition(1, 0.5...10, "How long displays must be unchanged after the parking display was changed")
        case .parkingDisplaysGoBack:
            Definition(5, 1...120, "For macOS to return the physical displays by itself, or to list the displays again")
        case .parkingRequest:
            Definition(5, 0.1...30, "For an application to answer one request of parktest. One can be slow while a game is in front")
        case .parkingWindowArrives:
            Definition(1, 0.25...10, "For a window to arrive after a move. After that, it was refused or comes too late")
        case .parkingWindowsReturn:
            Definition(10, 2...120, "For all windows to return, if an application does not answer")
        case .parkingWindowsMoveLate:
            Definition(6, 0.5...60, "After the parking display is gone, for macOS to move windows that reach past an edge")
        case .parkingSelfMoves:
            Definition(5, 2...100, .count, "How often a window may move away by itself after it was back. Then it is left there")
        case .parkingFightTime:
            Definition(10, 1...300, "The longest fight in fights-back")
        case .parkingFightMoves:
            Definition(10, 1...100, .count, "The most moves in fights-back")
        case .parkingTestAppOpens:
            Definition(10, 1...120, "For a test application to open its window")
        case .parkingTestAppQuits:
            Definition(5, 0.5...120, "For a test application to quit normally in reopens")
        case .parkingTestAppCloses:
            Definition(2, 0.5...30, "For a test application to end after it was closed by force")
        case .parkingTestAppRests:
            Definition(1, 0.1...60, "In reopens, how long the window is watched before quitting and after opening")
        case .parkingTestAppLastOutput:
            Definition(0.2, 0.05...5, "In fights-back, for the last count of Test Fighter to arrive")
        case .parkingOwnWindowsAppear:
            Definition(0.5, 0.1...10, "For the test windows of own to appear")
        case .parkingPauseBetweenLooks:
            Definition(0.05, 0.01...0.25, "Between two looks at displays and windows")
        case .parkingPauseBetweenTrialLooks:
            Definition(0.02, 0.01...0.25, "The same in fights-back and reopens, where moves are timed")
        case .parkingPauseBetweenReturns:
            Definition(0.2, 0.05...1, "Between two attempts to return windows")
        case .parkingPauseBeforeLastLook:
            Definition(0.4, 0.05...1, "Before the last look at returned windows, because some change a moment later")
        case .parkingLog:
            Definition(0.5, 0.05...5, "The longest that writing the log may hold up a run in all, and once more at its end")

        case .rescueRequest:
            Definition(1, 0.1...5, "For an application to answer one request. omnipark-check uses it too")
        case .rescueReading:
            Definition(4, 0.5...20, "From the start until the windows of every application are read")
        case .rescueMoving:
            Definition(7.5, 1...24, "From the start until the last window is moved")
        case .rescueWhole:
            Definition(8, 1.5...25, "From the start until the end")
        case .rescuePauseBeforeLastLook:
            Definition(0.4, 0.05...5, "Before the last look at moved windows, because some go back a moment later")
        case .rescueLastWindowList:
            Definition(0.5, 0.1...5, "The least time for a window list from macOS, even if the rest is used up")
        case .rescueMacOSDoesNotAnswer:
            Definition(9.5, 2...27, "From the start until the command gives up because macOS itself does not answer")
        case .rescueLog:
            Definition(0.2, 0.01...1, "The longest that writing the log may hold up a rescue in all, and once more at its end")

        case .checkRescueTime:
            Definition(10, 2.5...28, "The longest time that a rescue may take")
        case .checkTimeFrozen:
            Definition(45, 6...60, .wholeSeconds, "How long the frozen test application does not answer")
        case .checkTestWindowOpens:
            Definition(10, 1...120, "For a test window to open")
        case .checkWindowComesIntoView:
            Definition(1, 0.1...10, "For macOS to list a new test window as in view")
        case .checkWindowLeavesView:
            Definition(3, 0.1...30, "For a minimized or hidden test window to leave the view")
        case .checkWindowCloses:
            Definition(2, 0.5...30, "For macOS to stop listing a closed test window")
        case .checkFullscreenCloses:
            Definition(1.5, 0.5...30, "For the display to go back after the fullscreen window has closed")
        case .checkProgramEnds:
            Definition(2, 0.5...10, "For a program to end after it was stopped by force")
        case .checkLastOutput:
            Definition(1, 0.1...10, "For the last output of a program that has ended")
        case .checkStopEnds:
            Definition(10, 1...60, "After Ctrl-C, for the test windows to close")
        case .checkPauseAfterRescue:
            Definition(0.5, 0.1...5, "After each run of gather-windows, because a window can still be moving")
        case .checkPauseBetweenLooks:
            Definition(0.05, 0.01...0.25, "Between two looks at a test window that opens")
        case .checkPauseBetweenWindowLists:
            Definition(0.1, 0.01...0.25, "Between two looks at the window list after closing a test window, and all through many")
        case .checkManyWindowsOpen:
            Definition(60, 5...600, "In many, for all test windows to open")
        case .checkManyWindowsMove:
            Definition(10, 1...120, "In many, for all test windows to arrive after the check has moved them")
        case .checkParktestTime:
            Definition(600, 30...3000, "In many, how long parktest may take besides parking.timeHidden. Then it is asked to stop")
        case .checkParktestStops:
            Definition(300, 1...1800, "In many, for parktest to end after it was asked to stop, also with Ctrl-C. Then, and each time this has passed again, many says what is pending and goes on waiting")
        case .checkMemoryAnswer:
            Definition(2, 0.5...30, "In many, for macOS to say how much memory its window system uses")

        case .testAppsPauseBetweenLooks:
            Definition(0.1, 0.02...1, "Between two looks of a test application at its own new window")
        case .testAppsEqualLooks:
            Definition(5, 2...50, .count, "Equal looks in a row after which the window has settled")
        case .testAppsMostLooks:
            Definition(20, 2...100, .count, "The most looks while the window settles")
        case .testAppsStateChanges:
            Definition(5, 0.5...60, "For the window to be minimized, hidden or fullscreen")
        case .testAppsPauseBeforeFightingBack:
            Definition(0.15, 0.05...2, "Before Test Fighter moves its window back")
        case .testAppsPauseBeforeFreezing:
            Definition(0.5, 0.1...10, "Before Test Frozen stops answering, so that its window appears completely")
        case .testAppsPauseWhileFrozen:
            Definition(0.02, 0.01...0.25, "Between two looks at the clock while Test Frozen is frozen")
        case .testAppsPauseBetweenParentChecks:
            // With 1 second at most, a test application still closes within two after its starter ends.
            Definition(0.25, 0.05...1, "Between two looks at whether the program that started it still runs")
        case .testAppsLongestRun:
            // Longer than the 60 minutes that windows can be hidden.
            Definition(4200, 3900...86400, .wholeSeconds, "After this time a test application closes itself")
        }
    }

    public var group: String { String(rawValue.prefix { $0 != "." }) }

    // MARK: Text

    /// Such as "20 s", or "10" for a count.
    public func text(_ value: Double) -> String { definition.unit == .count ? number(value) : "\(number(value)) s" }
    public var standardText: String { text(definition.standard) }
    public var rangeText: String {
        "\(number(definition.range.lowerBound)) to \(text(definition.range.upperBound))"
            + (definition.unit == .seconds ? "" : ", whole numbers only")
    }

    /// Follows "must be".
    var acceptedText: String {
        let range = "from \(number(definition.range.lowerBound)) to \(number(definition.range.upperBound))"
        return switch definition.unit {
        case .seconds: "a number of seconds \(range)"
        case .wholeSeconds: "a whole number of seconds \(range)"
        case .count: "a whole number \(range)"
        }
    }

    func accepts(_ value: Double) -> Bool {
        // Also false for a value that is not a number.
        definition.range.contains(value) && (definition.unit == .seconds || value == value.rounded())
    }
}

func number(_ value: Double) -> String {
    let text = "\(value)"
    return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
}

extension Setting.Definition {
    fileprivate init(_ standard: Double, _ range: ClosedRange<Double>, _ purpose: String) {
        self.init(standard, range, .seconds, purpose)
    }
}
