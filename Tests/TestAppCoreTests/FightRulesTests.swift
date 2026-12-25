import CoreGraphics
import Testing

import TestAppCore

@Suite struct FightRulesTests {
    let home = CGRect(x: 100, y: 100, width: 400, height: 300)
    let away = CGRect(x: 900, y: 100, width: 400, height: 300)

    @Test func returnsAndCountsEveryTime() {
        var rules = FightRules(home: home)
        for turn in 1...5 {
            let returns = rules.shouldReturn(from: away)
            #expect(returns)
            rules.returned(to: home)
            #expect(rules.count == turn)
        }
    }

    @Test func resizingCountsAsAMove() {
        var rules = FightRules(home: home)
        let returns = rules.shouldReturn(from: CGRect(x: 100, y: 100, width: 500, height: 300))
        #expect(returns)
    }

    @Test func ignoresItsOwnMove() {
        var rules = FightRules(home: home)
        _ = rules.shouldReturn(from: away)
        let during = rules.shouldReturn(from: home)
        rules.returned(to: home)
        let afterwards = rules.shouldReturn(from: home)
        #expect(!during && !afterwards)
        #expect(rules.count == 1)
    }

    @Test func manyMovesDuringThePauseCauseOneReturn() {
        var rules = FightRules(home: home)
        let answers = (0..<20).map { rules.shouldReturn(from: away.offsetBy(dx: CGFloat($0 * 5), dy: 0)) }
        rules.returned(to: home)
        #expect(answers == [true] + Array(repeating: false, count: 19))
        #expect(rules.count == 1)
    }

    @Test func aCancelledReturnIsNotCountedAndCanBeTriedAgain() {
        var rules = FightRules(home: home)
        _ = rules.shouldReturn(from: away)
        rules.cancelReturn()
        #expect(rules.count == 0)
        let returns = rules.shouldReturn(from: away)
        #expect(returns)
    }

    @Test func doesNotLoopWhenMacOSChangesTheReturn() {
        var rules = FightRules(home: home)
        let nearby = home.offsetBy(dx: 0, dy: 25)
        _ = rules.shouldReturn(from: away)
        rules.returned(to: nearby)
        let ownLanding = rules.shouldReturn(from: nearby)
        let nextMove = rules.shouldReturn(from: away)
        #expect(!ownLanding)
        #expect(nextMove)
    }

    @Test func countsOnlyIfTheWindowMoved() {
        var rules = FightRules(home: home)
        _ = rules.shouldReturn(from: away)
        let refused = rules.returned(from: away, to: away)
        #expect(refused == ["macOS refused the return"])
        #expect(rules.count == 0)
        // No loop, but the next move is answered.
        let further = away.offsetBy(dx: 50, dy: 0)
        let answers = [rules.shouldReturn(from: away), rules.shouldReturn(from: further)]
        #expect(answers == [false, true])
        let returned = rules.returned(from: further, to: home)
        #expect(returned == ["moved back 1"])

        _ = rules.shouldReturn(from: away)
        let alreadyThere = rules.returned(from: home, to: home)
        #expect(alreadyThere == [])
        #expect(rules.count == 1)
    }

    /// Something else put the window almost back during the pause.
    @Test func countsAReturnOfOnePoint() {
        var rules = FightRules(home: home)
        _ = rules.shouldReturn(from: away)
        let lines = rules.returned(from: home.offsetBy(dx: 1, dy: 0), to: home)
        #expect(lines == ["moved back 1"])
    }

    @Test func saysIfTheReturnEndedElsewhere() {
        var rules = FightRules(home: home)
        _ = rules.shouldReturn(from: away)
        let lines = rules.returned(from: away, to: home.offsetBy(dx: 0, dy: 25))
        #expect(lines == ["macOS changed the return to 100,125,400,300", "moved back 1"])
    }

    @Test func aHugePlaceIsNoProblem() {
        #expect(CGRect(x: -1.4, y: 1e20, width: 800.6, height: 600).numbers == "-1,1e+20,801,600")
    }

    @Test func flippingTwiceGivesTheSameFrame() {
        let flipped = home.flipped(mainDisplayHeight: 1890)
        #expect(flipped == CGRect(x: 100, y: 1490, width: 400, height: 300))
        #expect(flipped.flipped(mainDisplayHeight: 1890) == home)
    }
}
