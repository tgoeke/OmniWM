import CoreGraphics
import Testing

@testable import CheckCore

@Suite struct HideWatchTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    private let parking = CGRect(x: 1000, y: 1000, width: 500, height: 500)
    private let windows = (1...2).map {
        Window(
            number: $0, pid: 1, application: "Notes", isTest: false, isOnScreen: true,
            frame: CGRect(x: 10 * $0, y: 10, width: 200, height: 100))
    }

    /// `true` for a look at which all were hidden.
    private func watch(_ looks: [(Double, Bool)]) -> HideWatch {
        var watch = HideWatch(before: windows, wanted: [1, 2])
        for (time, isHidden) in looks {
            let now = windows.map { window in
                var window = window
                if isHidden { window.frame.origin = CGPoint(x: 1100, y: 1100) }
                return window
            }
            watch.note(now, physical: [screen], parking: parking, at: .seconds(time))
        }
        return watch
    }

    /// One look proves nothing about the time before and after it.
    @Test func theTimeHiddenHasTwoLimits() {
        let once = watch([(0, false), (10, true), (10.1, false)])
        #expect(once.timeHidden == .zero ... .seconds(10.1))
        let twice = watch([(0, false), (1, true), (20.5, true), (21, false)])
        #expect(twice.timeHidden == .seconds(19.5) ... .seconds(21))
        #expect(twice.timeToHide == .seconds(1) && twice.timeToReturn() == .seconds(0.5))
        #expect(watch([(0, false)]).timeHidden == .zero ... .zero)
    }

    @Test func aReturnThatWasNotSeenHasNoTime() {
        #expect(watch([(0, false), (1, true)]).timeToReturn() == nil)
        #expect(watch([(1, true), (2, false)]).timeToHide == nil)
    }

    @Test func otherWindowsDoNotCount() {
        var watch = HideWatch(before: windows, wanted: [1])
        var now = windows
        now[1].frame.origin = CGPoint(x: 1100, y: 1100)
        watch.note(now, physical: [screen], parking: parking, at: .zero)
        #expect(watch.hidden == [] && watch.hiddenNow == 1)
    }
}
