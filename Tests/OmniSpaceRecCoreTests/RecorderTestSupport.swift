import Foundation
import Synchronization
@testable import OmniSpaceRecCore

/// The synthetic CLI from Fixtures, installed in its own temporary folder.
final class FakeCLI: Sendable, OmniSpaceLocating {
    static let pid: Int32 = 900
    let folder: URL
    let path: String
    let hasPid: Bool

    init(mode: String = "ok", hasPid: Bool = true) throws {
        self.hasPid = hasPid
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("osrec-fake-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = folder.appendingPathComponent("osctl")
        path = script.path
        let source = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("fake-osctl.sh")
        try FileManager.default.copyItem(at: source, to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        try folder.path.write(toFile: path + ".state", atomically: true, encoding: .utf8)
        try set(mode: mode)
        try setUp(true)
    }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func set(mode: String) throws { try mode.write(to: folder.appendingPathComponent("mode"), atomically: true, encoding: .utf8) }
    /// Whether subscriptions stay open.
    func setUp(_ up: Bool) throws {
        let file = folder.appendingPathComponent("up")
        if up { try Data().write(to: file) } else { try FileManager.default.removeItem(at: file) }
    }
    var calls: [String] {
        ((try? String(contentsOf: folder.appendingPathComponent("calls"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }
    func locate() -> OmniSpaceLocation? { OmniSpaceLocation(cliPath: path, bundleId: "works.summitcode.omnispacewm", pid: hasPid ? Self.pid : nil) }
}

struct NothingRunning: OmniSpaceLocating { func locate() -> OmniSpaceLocation? { nil } }

struct FixedWindowServer: WindowServerReading {
    var result: WindowServerCapture?
    static let synthetic = FixedWindowServer(result: .init(windows: [
        11: .init(pid: 501, state: .init(frame: Rect(x: 0, y: 0, width: 800, height: 600), layer: 0, isOnscreen: true, alpha: 1)),
        99: .init(pid: 503, state: .init(frame: Rect(x: 5, y: 5, width: 50, height: 50), layer: 25, isOnscreen: true, alpha: 1)),
    ], missionControl: false))
    func capture() -> WindowServerCapture? { result }
}

struct FixedConditions: ConditionsReading {
    func read(missionControl: Bool?) -> Conditions { Conditions(screenLocked: false, displaysAsleep: false, missionControl: missionControl) }
}

/// Both clocks, moved only by the test.
final class FakeClock: Sendable {
    static let epoch: Int64 = 1_797_962_400_000
    private let elapsed = Mutex<Int64>(0)
    var ms: Int64 { elapsed.withLock { $0 } }
    func advance(_ ms: Int64) { elapsed.withLock { $0 += ms } }
    var clock: RecorderClock { RecorderClock(wall: { Self.epoch + self.ms }, uptime: { self.ms }) }
}

/// Returns the current synthetic state, stamped with the fake time.
final class ScriptedSnapshots: Sendable, SnapshotTaking {
    private let state = Mutex((windows: [WindowState](), unavailable: [String](), taken: 0))
    /// Session conditions by fake uptime.
    private let conditions = Mutex<@Sendable (Int64) -> Conditions>({ _ in Synthetic.clear })
    private let clock: FakeClock
    init(_ clock: FakeClock) { self.clock = clock }
    func set(conditions new: @escaping @Sendable (Int64) -> Conditions) { conditions.withLock { $0 = new } }
    var taken: Int { state.withLock { $0.taken } }
    func set(_ windows: [WindowState], unavailable: [String] = []) { state.withLock { ($0.windows, $0.unavailable) = (windows, unavailable) } }
    func take() -> Snapshot {
        let conditions = conditions.withLock { $0 }(clock.ms)
        return state.withLock {
            $0.taken += 1
            return Synthetic.snapshot(FakeClock.epoch + clock.ms, $0.windows, conditions: conditions, unavailable: $0.unavailable)
        }
    }
}

final class MemoryJournal: Sendable, JournalAppending {
    struct Failure: Error {}
    private let state = Mutex((records: [Record](), next: AppendResult(rotated: false, foreignWrite: false), fails: false))
    var records: [Record] { state.withLock { $0.records } }
    var kinds: [Record.Kind] { records.map(\.kind) }
    func failNext(_ fails: Bool) { state.withLock { $0.fails = fails } }
    func reportNext(rotated: Bool = false, foreignWrite: Bool = false) {
        state.withLock { $0.next = AppendResult(rotated: rotated, foreignWrite: foreignWrite) }
    }
    func append(_ records: [Record]) throws -> AppendResult {
        try state.withLock {
            if $0.fails { throw Failure() }
            $0.records += records
            defer { $0.next = AppendResult(rotated: false, foreignWrite: false) }
            return $0.next
        }
    }
}

/// Answers from a list and remembers what it was asked to run.
final class ScriptedRunner: Sendable, ProcessRunning {
    let calls = Mutex<[[String]]>([])
    private let answer: @Sendable ([String]) -> ProcessEnd
    private let output: @Sendable () -> String
    let socketPassed = Mutex<[Bool]>([])
    init(output: @escaping @Sendable () -> String = { "" }, _ answer: @escaping @Sendable ([String]) -> ProcessEnd) {
        (self.output, self.answer) = (output, answer)
    }
    func run(_ path: String, _ arguments: [String], passesSocket: Bool, timeoutMs: Int, cancel: Cancellation?) -> ProcessOutcome {
        calls.withLock { $0.append(arguments) }
        socketPassed.withLock { $0.append(passesSocket) }
        return ProcessOutcome(end: answer(arguments), output: Data(output().utf8))
    }
    func stream(_ path: String, _ arguments: [String], passesSocket: Bool, startTimeoutMs: Int, cancel: Cancellation, onOutput: (Data) -> Bool) -> ProcessEnd {
        calls.withLock { $0.append(arguments) }
        socketPassed.withLock { $0.append(passesSocket) }
        return answer(arguments)
    }
}

func allFiles(_ folder: URL) throws -> Data {
    try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).reduce(into: Data()) { $0 += try Data(contentsOf: $1) }
}
