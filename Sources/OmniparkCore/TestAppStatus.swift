import Foundation

/// The test application that a trial started, as seen from outside.
public struct TestAppStatus: Equatable, Sendable {
    public enum End: Sendable { case normal, other }

    public var pid: Int32
    /// Everything that it printed. A test application never prints a title.
    public var output: String
    /// Nil while it runs.
    public var end: End?

    public init(pid: Int32, output: String = "", end: End? = nil) {
        self.pid = pid
        self.output = output
        self.end = end
    }

    /// The last piece is empty, or a line that has not arrived completely.
    private var lines: [Substring] { output.split(separator: "\n", omittingEmptySubsequences: false).dropLast() }

    /// Nil until the window is ready.
    var window: Int? {
        lines.first { $0.hasPrefix("opened ") }?.split(separator: " ")
            .first { $0.hasPrefix("window=") }.flatMap { Int($0.dropFirst(7)) }
    }

    /// How often Test Fighter says that it moved its window back.
    var returns: Int {
        let word = "moved back "
        return lines.last { $0.hasPrefix(word) }.flatMap { Int($0.dropFirst(word.count)) } ?? 0
    }

    /// Whether Test Reopener found a saved position when it started. Nil until it says so.
    var foundPosition: Bool? {
        if lines.contains("asked for the remembered position") { return true }
        return lines.contains("no position is remembered") ? false : nil
    }
}
