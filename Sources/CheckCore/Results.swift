/// The raw value is the number of the acceptance criterion in its story.
protocol Judged: CaseIterable, Hashable, RawRepresentable<Int> {
    var name: String { get }
}

/// The numbers are those of the acceptance criteria in story S1.03.
enum Criterion: Int, Judged {
    case rescue = 1, nothingElse, dryRun, frozen, statuses, skipped, titles

    var name: String {
        switch self {
        case .rescue: "A lost window comes back at its size"
        case .nothingElse: "No other window moves"
        case .dryRun: "--dry-run lists the lost windows and moves nothing"
        case .frozen: "A frozen application does not hold it up"
        case .statuses: "Exit statuses"
        case .skipped: "Windows hidden on purpose are skipped"
        case .titles: "No title is printed"
        }
    }
}

struct Results<Criterion: Judged> {
    private struct Result {
        var failures: [String] = []
        var missing: [String] = []
        var measurements: [String] = []
        var runs = 0
    }

    private var results: [Criterion: Result] = [:]
    private var finished: Set<Criterion> = []
    var notes: [String] = []

    /// Counts a fault again each time it shows.
    private(set) var failureCount = 0
    var hasFailure: Bool { failureCount > 0 }

    func hasFailed(_ criterion: Criterion) -> Bool { results[criterion]?.failures.isEmpty == false }

    /// All of its cases were reached, so an early end of the check does not change its result any more.
    mutating func finish(_ criterion: Criterion) { finished.insert(criterion) }

    func isFinished(_ criterion: Criterion) -> Bool { finished.contains(criterion) }

    mutating func failed(_ criterion: Criterion, _ text: String) {
        failureCount += 1
        // The same fault can show in every run.
        guard results[criterion]?.failures.contains(text) != true else { return }
        results[criterion, default: Result()].failures.append(text)
    }

    mutating func couldNotRun(_ criterion: Criterion, _ text: String) {
        results[criterion, default: Result()].missing.append(text)
    }

    mutating func measured(_ criterion: Criterion, _ text: String) {
        // The same can be measured in every run.
        guard results[criterion]?.measurements.contains(text) != true else { return }
        results[criterion, default: Result()].measurements.append(text)
    }

    mutating func replace(_ criterion: Criterion, _ text: String) {
        results[criterion, default: Result()].measurements = [text]
    }

    mutating func measuredRun(_ criterion: Criterion) {
        let runs = results[criterion, default: Result()].runs + 1
        results[criterion, default: Result()].runs = runs
        replace(criterion, "positions compared around \(runs) \(runs == 1 ? "run" : "runs")")
    }

    mutating func judge(_ criterion: Criterion, _ isRight: Bool, _ right: String?, _ wrong: String) {
        if !isRight { failed(criterion, wrong) } else if let right { measured(criterion, right) }
    }

    func report(stoppedBecause reason: String?, without open: Set<Criterion> = []) -> CheckReport {
        var lines: [String] = []
        var failed = 0
        var notRun = 0
        for criterion in Criterion.allCases where !open.contains(criterion) {
            let result = results[criterion] ?? Result()
            let word: String
            var details = result.failures
            if !result.failures.isEmpty {
                failed += 1
                word = "FAILED "
            } else if !result.missing.isEmpty || result.measurements.isEmpty {
                notRun += 1
                word = "not run"
                details = result.missing + result.measurements
            } else if reason != nil, !finished.contains(criterion) {
                // Some of its cases may not have been reached.
                notRun += 1
                word = "not run"
                details = ["passed only until the check ended early"] + result.measurements
            } else {
                word = "passed "
                details = result.measurements
            }
            let detail = details.isEmpty ? "" : " (\(details.joined(separator: "; ")))"
            lines.append("\(word) \(criterion.rawValue). \(criterion.name)\(detail)")
        }
        for note in notes where !lines.contains(note) { lines.append(note) }
        if let reason { lines.append(reason) }
        lines.append("\(failed) failed, \(notRun) not run")
        return CheckReport(lines: lines, status: failed > 0 ? 1 : notRun > 0 || reason != nil ? 2 : 0)
    }
}

extension Results<Criterion> {
    mutating func expect(_ run: Run, status: Int32, _ when: String) {
        judge(
            .statuses, run.status == status, "\(status) \(when)", "\(run.status) and not \(status) \(when)")
    }
}
