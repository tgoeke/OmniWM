import Testing

@testable import OmniparkCore

/// How `parktest` finds a saved window among those that an application lists.
@Suite struct WindowNumbersTests {
    private var numbers = WindowNumbers()
    private var asked: [Int] = []

    /// Window 3 has number 103, and so on.
    private mutating func find(
        _ number: Int, among windows: Range<Int> = 0..<20, silent: Set<Int> = [], answers: Bool = true
    ) throws(NoAnswer) -> Int? {
        asked = []
        var asked: [Int] = []
        defer { self.asked = asked }
        return try numbers.find(number, among: Array(windows)) { (window) throws(NoAnswer) in
            asked.append(window)
            if silent.contains(window) { throw NoAnswer() }
            return 100 + window
        } answers: { answers }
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
        var silent = SilentApplications()
        for _ in 0..<3 {
            #expect(!silent.contains(1))
            silent.note(1, answers: true)
        }
        #expect(silent.contains(1) && !silent.contains(2))
    }

    @Test mutating func findsAWindowThatAnswersAgain() throws {
        for _ in 0..<3 { #expect(throws: NoAnswer.self) { try find(100, silent: [0]) } }
        #expect(try find(100) == 0)
    }
}
