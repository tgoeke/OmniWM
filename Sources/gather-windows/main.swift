import Foundation
import OmniparkCore
import OmniparkMac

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

// Every step after RunningMac() has its own limit, so this only ends a run that has moved nothing.
Thread.detachNewThread {
    Thread.sleep(forTimeInterval: Limits.watchdog / .seconds(1))
    say("macOS did not answer. Nothing was moved.", to: STDERR_FILENO)
    _exit(2)
}

let report = Gather(options, start: start).run(on: RunningMac())
say(report.text, to: report.status == 2 ? STDERR_FILENO : STDOUT_FILENO)
// Leaves threads behind that still wait for an application.
_exit(report.status)
