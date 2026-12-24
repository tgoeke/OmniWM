import CoreGraphics
import Testing

import TestAppCore

@Suite struct SettlingRuleTests {
    let asked = CGRect(x: 100, y: 100, width: 400, height: 300)
    let corrected = CGRect(x: 60, y: 100, width: 400, height: 300)

    @Test func aStillWindowSettlesAfterEnoughReadings() {
        #expect(answers(for: Array(repeating: asked, count: 5)) == [false, false, false, false, true])
    }

    @Test func aLateCorrectionStartsTheCountAgain() {
        let readings = Array(repeating: asked, count: 4) + Array(repeating: corrected, count: 5)
        #expect(answers(for: readings) == Array(repeating: false, count: 8) + [true])
    }

    @Test func aWindowThatKeepsMovingNeverSettles() {
        let readings = (0..<SettlingRule.mostReadings).map { asked.offsetBy(dx: CGFloat($0), dy: 0) }
        #expect(!answers(for: readings).contains(true))
    }

    private func answers(for readings: [CGRect]) -> [Bool] {
        var rule = SettlingRule()
        return readings.map { rule.isSettled(at: $0) }
    }
}
