/// Finds the window with a number among those that an application lists, and asks as few of them as it can.
public struct WindowNumbers: Sendable {
    /// The number of each window that said it.
    private var known: [Int: Int] = [:]
    /// One search does not wait for more windows than this. One that refuses at once costs nothing.
    static let mostRefusals = 2
    /// How often each window did not answer.
    private var refusals: [Int: Int] = [:]

    public init() {}

    /// Nil if none has the number. A window that did not answer before comes last, so that it does not hold up
    /// the others again. It is still asked, because it can answer later.
    /// So a window can be missed once, and found by the next search.
    /// A refusal is slow if it took about as long as `slow`. `answers` says whether the application answers at all. If not, no other window is asked.
    public mutating func find(
        _ number: Int, among windows: [Int], ask: (Int) throws(NoAnswer) -> Int?,
        now: () -> Duration, slow: Duration, answers: () -> Bool
    ) throws(NoAnswer) -> Int? {
        if let window = windows.first(where: { known[$0] == number }) { return window }
        let unknown = windows.enumerated().filter { known[$0.element] == nil }
            .sorted { (refusals[$0.element, default: 0], $0.offset) < (refusals[$1.element, default: 0], $1.offset) }
        var slowRefusals = 0
        var isAnySilent = false
        for (_, window) in unknown {
            let start = now()
            do {
                known[window] = try ask(window)
                refusals[window] = nil
                if known[window] == number { return window }
            } catch {
                refusals[window, default: 0] += 1
                isAnySilent = true
                // Enough without the next question, which could take as long again.
                if now() - start >= slow / 2, slowRefusals + 1 == Self.mostRefusals { break }
                // Asking whether the application answers can be slow too.
                guard answers() else { break }
                if now() - start >= slow / 2 { slowRefusals += 1 }
                if slowRefusals == Self.mostRefusals { break }
            }
        }
        // It could be one that did not answer.
        if isAnySilent { throw NoAnswer() }
        return nil
    }
}
