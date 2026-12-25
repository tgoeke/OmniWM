/// Finds the window with a number among those that an application lists, and asks as few of them as it can.
public struct WindowNumbers: Sendable {
    /// The number of each window that said it.
    private var known: [Int: Int] = [:]
    /// How often each window did not answer.
    private var refusals: [Int: Int] = [:]

    public init() {}

    /// Nil if none has the number. A window that did not answer before comes last, so that it does not hold up
    /// the others again. It is still asked, because it can answer later.
    /// `answers` says whether the application answers at all. If not, no other window is asked.
    public mutating func find(
        _ number: Int, among windows: [Int], ask: (Int) throws(NoAnswer) -> Int?, answers: () -> Bool
    ) throws(NoAnswer) -> Int? {
        if let window = windows.first(where: { known[$0] == number }) { return window }
        let unknown = windows.enumerated().filter { known[$0.element] == nil }
            .sorted { (refusals[$0.element, default: 0], $0.offset) < (refusals[$1.element, default: 0], $1.offset) }
        var isAnySilent = false
        for (_, window) in unknown {
            do {
                known[window] = try ask(window)
                refusals[window] = nil
                if known[window] == number { return window }
            } catch {
                refusals[window, default: 0] += 1
                isAnySilent = true
                if !answers() { break }
            }
        }
        // It could be one that did not answer.
        if isAnySilent { throw NoAnswer() }
        return nil
    }
}
