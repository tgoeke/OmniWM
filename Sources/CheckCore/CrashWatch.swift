/// Tells a `parktest` that was ended by force from one that ended by itself, and from a later `parktest restore`.
/// One that ends by itself first returns the windows and removes its display, which takes several looks.
struct CrashWatch {
    /// Those that ran at every look since windows were first hidden. Any other one came later or ended first.
    private var holders: Set<Int32> = []
    /// At the last look at which it still ran.
    private var hiddenAtLast = 0
    private(set) var mostHidden = 0
    private(set) var hasCrashed = false

    /// `hidden` is nil if the windows could not be read, and `running` if the processes could not. True once, when
    /// the crash shows.
    mutating func note(hidden: Int?, running: Set<Int32>?) -> Bool {
        guard !hasCrashed, let running else { return false }
        if holders.isEmpty {
            guard let hidden, hidden > 0 else { return false }
            (holders, hiddenAtLast, mostHidden) = (running, hidden, hidden)
            return false
        }
        let remaining = holders.intersection(running)
        guard remaining.isEmpty else {
            holders = remaining
            // Without a look, nobody knows whether it has returned them.
            hiddenAtLast = hidden ?? 0
            mostHidden = max(mostHidden, hiddenAtLast)
            return false
        }
        holders = []
        hasCrashed = hiddenAtLast > 0
        return hasCrashed
    }
}
