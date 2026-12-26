/// Changes units. Nothing here waits.
extension Duration {
    /// Exact to the microsecond, so that 0.02 is the same as 20 milliseconds.
    public init(inSeconds seconds: Double) { self = .microseconds(Int64((seconds * 1_000_000).rounded())) }

    public static func minutes(_ count: Int) -> Duration { .seconds(count * 60) }

    public var inSeconds: Double { self / .seconds(1) }

    /// Such as "2 minutes", "1 second" or "90 seconds".
    public var plainText: String {
        let isMinutes = self >= .minutes(1) && inSeconds.truncatingRemainder(dividingBy: 60) == 0
        let count = isMinutes ? inSeconds / 60 : inSeconds
        return "\(number(count)) \(isMinutes ? "minute" : "second")\(count == 1 ? "" : "s")"
    }
}
