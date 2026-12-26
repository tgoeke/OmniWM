import Foundation
import OmniSpaceParkCore
import OmniSpaceParkMac
import OmniSpaceParkSettings

// Output that nobody reads must not end the test before the windows are back.
signal(SIGPIPE, SIG_IGN)

let command: ParkingCommand
do {
    command = try ParkingCommand(Array(CommandLine.arguments.dropFirst()))
} catch {
    say("parktest: \(error)\n\(ParkingCommand.usage)", to: STDERR_FILENO)
    exit(2)
}

// Before the settings are read, so that a mistake there does not matter.
if command == .log {
    let answer = LogFolder.standard.last().answer(for: .standard)
    say(answer.text, to: answer.status == 0 ? STDOUT_FILENO : STDERR_FILENO)
    exit(answer.status)
}

// ospark-check starts it too, with its own settings.
let file = SettingsFile.fromStarter()
if let answer = ParkingReport.withoutMac(command, settings: file) {
    say(answer.text, to: command == .settings ? STDOUT_FILENO : STDERR_FILENO)
    exit(answer.status)
}

let stop = StopRequest()
let running = RunningParkingMac(stop: stop, settings: file.settings)
let log = command.logTitle.map { title in
    RunLog(
        title, of: file.settings, pid: getpid(),
        to: LogFile(tool: "parktest", patience: file.settings.time(.parkingLog)),
        start: Date(timeIntervalSinceNow: -running.now.inSeconds))
}
let mac: any ParkingMac = log.map { LoggedParkingMac(running, log: $0) } ?? running

/// The log comes first, because printing waits for a reader.
@MainActor func finish(_ report: ParkingReport) -> Never {
    let problem = log?.end(report.text, status: report.status)
    sayLast(report.text, to: report.isRefusal ? STDERR_FILENO : STDOUT_FILENO)
    if let problem { sayLast(problem, to: STDERR_FILENO) }
    exit(report.status)
}

if command == .restore {
    // Ctrl-C ends this at once. The saved positions stay, so it can be run again.
    withExtendedLifetime(log.map { logInterruptions(in: $0) }) {
        finish(ParkingRestore(on: mac, settings: file).run())
    }
}
guard let test = ParkingTest(command, on: mac, settings: file.settings) else {
    let plan = ParkingReport.plan(on: mac)
    say(plan.text, to: plan.isRefusal ? STDERR_FILENO : STDOUT_FILENO)
    exit(plan.status)
}

// Ctrl-Z would leave the windows hidden.
signal(SIGTSTP, SIG_IGN)
let signals = stop.listen { say("Stopping. The windows return or close first, and then the parking display is removed.", to: STDERR_FILENO) }
let report = withExtendedLifetime(signals) { test.run() }
// Everything is cleaned up, so Ctrl-C may end the program even if nobody reads the result.
for source in signals { source.cancel() }
for number in StopRequest.signals { signal(number, SIG_DFL) }
finish(report)
