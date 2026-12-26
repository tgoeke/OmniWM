import Testing

@testable import OmniSpaceParkCore

/// How `parktest` finds a saved window among those that an application lists.
@Suite struct WindowNumbersTests {
    private var numbers = WindowNumbers()
    private var asked: [Int] = []

    /// Window 3 has number 103, and so on.
    private mutating func find(
        _ number: Int, among windows: Range<Int> = 0..<20, silent: Set<Int> = [], quick: Bool = false, answers: Bool = true
    ) throws(NoAnswer) -> Int? {
        asked = []
        var asked: [Int] = []
        defer { self.asked = asked }
        var now = Duration.zero
        return try numbers.find(
            number, among: Array(windows),
            ask: { (window) throws(NoAnswer) in
                asked.append(window)
                guard silent.contains(window) else { return 100 + window }
                if !quick { now += .seconds(5) }
                throw NoAnswer()
            }, now: { now }, slow: .seconds(5), answers: { answers })
    }

    @Test mutating func asksAWindowOnlyUntilItsNumberIsKnown() throws {
        #expect(try find(103) == 3 && asked == [0, 1, 2, 3])
        #expect(try find(101) == 1 && asked.isEmpty)
        #expect(try find(104) == 4 && asked == [4])
        #expect(try find(999) == nil)
    }

    @Test mutating func asksAFrozenApplicationOnlyOnce() {
        #expect(throws: NoAnswer.self) { try find(105, silent: Set(0..<20), answers: false) }
        #expect(asked == [0])
    }

    @Test mutating func aSilentWindowDoesNotHoldUpTheOthersAgain() throws {
        #expect(try find(101, silent: [0]) == 1 && asked == [0, 1])
        #expect(try find(102, silent: [0]) == 2 && asked == [2])
        #expect(throws: NoAnswer.self) { try find(100, silent: [0]) }
    }

    /// 100 windows that do not answer cost 200 requests here, and `SilentApplications` stops that much earlier.
    @Test mutating func manySilentWindowsDoNotMultiply() throws {
        var count = 0
        for number in 100..<200 {
            #expect(throws: NoAnswer.self) { try find(number, among: 0..<100, silent: Set(0..<100)) }
            count += asked.count
        }
        #expect(count == 200)
        var silent = SilentApplications(request: .seconds(5))
        for _ in 0..<3 {
            #expect(!silent.contains(1))
            silent.note(1, after: .seconds(5), answers: true)
            silent.note(2, after: .zero, answers: true)
        }
        #expect(silent.contains(1) && !silent.contains(2))
    }

    /// Refusals that come at once hold up nothing, so the search goes on to the last window.
    @Test mutating func quickRefusalsDoNotEndTheSearch() throws {
        #expect(try find(119, silent: Set(0..<19), quick: true) == 19)
    }

    /// The windows refuse at once, but the application takes long to say that it answers.
    @Test mutating func slowAnswersOfTheApplicationEndTheSearch() {
        var now = Duration.zero
        var count = 0
        #expect(throws: NoAnswer.self) {
            try numbers.find(
                1, among: Array(0..<30), ask: { (_) throws(NoAnswer) in throw NoAnswer() }, now: { now },
                slow: .seconds(5),
                answers: {
                    now += .seconds(4)
                    count += 1
                    return true
                })
        }
        #expect(count == 2)
    }

    /// The second slow refusal is enough, and one more question could take as long again.
    @Test mutating func asksNothingMoreAfterTheLastSlowRefusal() {
        var now = Duration.zero
        var count = 0
        #expect(throws: NoAnswer.self) {
            try numbers.find(
                1, among: Array(0..<30),
                ask: { (_) throws(NoAnswer) in
                    now += .seconds(5)
                    throw NoAnswer()
                }, now: { now }, slow: .seconds(5),
                answers: {
                    now += .seconds(4)
                    count += 1
                    return true
                })
        }
        #expect(count == 1 && now == .seconds(14))
    }

    @Test mutating func findsAWindowThatAnswersAgain() throws {
        for _ in 0..<3 { #expect(throws: NoAnswer.self) { try find(100, silent: [0]) } }
        #expect(try find(100) == 0)
    }
}
