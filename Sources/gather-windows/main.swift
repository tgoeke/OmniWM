import Foundation
import OmniparkCore
import OmniparkMac
import OmniparkSettings
import Synchronization

let start = ContinuousClock.now

func say(_ text: String, to descriptor: Int32 = STDOUT_FILENO) {
    let bytes = Array((text + "\n").utf8)
    _ = write(descriptor, bytes, bytes.count)
}

// Output that nobody reads must not end the command halfway.
signal(SIGPIPE, SIG_IGN)

let options: GatherOptions
do {
    options = try GatherOptions(Array(CommandLine.arguments.dropFirst()))
} catch {
    say("gather-windows: \(error)\n\(GatherOptions.usage)", to: STDERR_FILENO)
    exit(2)
}

// A mistake in the settings must never stop a rescue. So it is named after the rescue: writing waits if
// nobody reads the output.
let file = SettingsFile.fromStarter()
let mistakes = file.problem.map { $0 + "\nThe defaults were used." }
let limits = Limits(file.settings)
/// The exit status, once the rescue is over.
let finished = Mutex<Int32?>(nil)

// Every step after RunningMac(request:) has its own limit, so this only ends a run that has moved nothing,
// or one whose output nobody reads.
Thread.detachNewThread {
    Thread.sleep(forTimeInterval: max(0, (start + limits.watchdog - .now).inSeconds))
    if let status = finished.withLock({ $0 }) { _exit(status) }
    say("macOS did not answer. Nothing was moved.", to: STDERR_FILENO)
    // Short enough for a pipe that nobody reads.
    if let mistakes { say(String(mistakes.prefix(4000)), to: STDERR_FILENO) }
    _exit(2)
}

let mac = RunningMac(request: limits.request)
Thread.detachNewThread {
    let report = Gather(options, limits: limits, start: start).run(on: mac)
    finished.withLock { $0 = report.status }
    say(report.text, to: report.status == 2 ? STDERR_FILENO : STDOUT_FILENO)
    if let mistakes { say(mistakes, to: STDERR_FILENO) }
    // Leaves threads behind that still wait for an application.
    _exit(report.status)
}
// macOS reports a change of the displays here.
while true { CFRunLoopRun() }
