import Foundation
import OmniSpaceParkSettings
import Synchronization

/// A program that this command started, with everything it printed.
final class Child: Sendable {
    let pid: pid_t
    /// `parktest` must return the windows first, so it is only asked to stop, as with Ctrl-C.
    let endsItself: Bool
    private let settings: Settings
    private let process: Process
    private let running: DispatchGroup
    private let reading = DispatchGroup()
    private let bytes = Mutex<[UInt8]>([])

    fileprivate init(_ program: URL, _ arguments: [String], _ settings: Settings, endsItself: Bool) throws {
        let process = Process()
        let running = DispatchGroup()
        let pipe = Pipe()
        process.executableURL = program
        process.arguments = arguments
        process.environment = settings.environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        process.terminationHandler = { _ in running.leave() }
        running.enter()
        do { try process.run() } catch {
            running.leave()
            throw error
        }
        self.endsItself = endsItself
        self.settings = settings
        self.process = process
        self.running = running
        pid = process.processIdentifier

        reading.enter()
        Thread.detachNewThread { [self] in
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = read(pipe.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                bytes.withLock { $0 += buffer[..<count] }
            }
            reading.leave()
        }
    }

    var output: String { bytes.withLock { String(decoding: $0, as: UTF8.self) } }
    var hasEnded: Bool { waitForEnd(.zero) }

    @discardableResult
    func waitForEnd(_ limit: Duration) -> Bool { running.wait(timeout: .now() + limit.inSeconds) == .success }

    /// Everything that was printed, once the program has ended. Not complete if the end did not arrive in time.
    func finalOutput() -> (text: String, isComplete: Bool) {
        let isComplete = reading.wait(timeout: .now() + settings.time(.checkLastOutput).inSeconds) == .success
        return (output, isComplete)
    }

    /// A signal is given as the shell gives it, as 128 and its number.
    var status: Int32 { process.terminationStatus + (process.terminationReason == .uncaughtSignal ? 128 : 0) }

    /// Works on a frozen program too, but only asks one that ends itself.
    func stop() {
        if !hasEnded { kill(pid, endsItself ? SIGINT : SIGKILL) }
    }

    /// As long as it takes for one that ends itself, because it may still have windows to return.
    func waitForStop() {
        if endsItself { running.wait() } else { waitForEnd(settings.time(.checkProgramEnds)) }
    }
}

/// Every program that was started, so that none stays behind.
final class Children: Sendable {
    struct Stopped: Error {}

    private struct State {
        var isStopped = false
        var children: [Child] = []
        var signals = 0
    }

    private let settings: Settings
    private let state = Mutex(State())

    init(_ settings: Settings) { self.settings = settings }

    var areStopped: Bool { state.withLock(\.isStopped) }
    /// How often somebody pressed Ctrl-C or asked in a similar way.
    var signalCount: Int { state.withLock(\.signals) }

    func has(_ pid: Int32) -> Bool { state.withLock { $0.children.contains { $0.pid == pid } } }

    func noteSignal() { state.withLock { $0.signals += 1 } }

    func start(_ program: URL, _ arguments: [String], endsItself: Bool = false) throws -> Child {
        try state.withLock { state in
            guard !state.isStopped else { throw Stopped() }
            let child = try Child(program, arguments, settings, endsItself: endsItself)
            state.children.append(child)
            return child
        }
    }

    /// After `forGood`, nothing can be started any more.
    func stopAll(forGood: Bool = false) {
        let children = state.withLock { state in
            if forGood { state.isStopped = true }
            defer { state.children = [] }
            return state.children
        }
        // While the test windows are still open, so that parktest can return them too.
        for group in [children.filter(\.endsItself), children.filter { !$0.endsItself }] {
            for child in group { child.stop() }
            for child in group { child.waitForStop() }
        }
    }
}

/// Stops the children on Ctrl-C and similar requests. If this command crashes or is killed,
/// the test applications notice and close themselves. Another signal waits until the first one is dealt with, or it
/// would find no children and end this command while `parktest` still returns the windows. `waitFirst` can keep
/// the children running for a time.
func stopOnSignals(
    _ children: Children, signals: [Int32] = [SIGINT, SIGTERM, SIGHUP], waitFirst: @escaping @Sendable () -> Void = {},
    then end: @escaping @Sendable () -> Void
) -> [any DispatchSourceSignal] {
    let queue = DispatchQueue(label: "signals", qos: .userInitiated)
    // Another one, because stopping can take long, and each signal must be noticed at once.
    let stopping = DispatchQueue(label: "stopping", qos: .userInitiated)
    return signals.map { number in
        // Replaces the default action. Unlike SIG_IGN, it is not passed on to the children.
        signal(number) { _ in }
        let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
        source.setEventHandler {
            children.noteSignal()
            stopping.async {
                waitFirst()
                children.stopAll(forGood: true)
                end()
            }
        }
        source.resume()
        return source
    }
}

/// Waits for a `parktest` that somebody started by hand, because it still has to return the windows. `running` gives
/// every `parktest`. Calls `stillRuns` at once and for every further signal.
func waitForOthers(_ children: Children, pause: Duration, running: () -> Set<Int32>?, stillRuns: () -> Void) {
    var signals = 0
    while running()?.contains(where: { !children.has($0) }) == true {
        if children.signalCount > signals {
            signals = children.signalCount
            stillRuns()
        }
        Thread.sleep(forTimeInterval: pause.inSeconds)
    }
}
