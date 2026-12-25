import Foundation
import OmniparkCore
import OmniparkMac
import OmniparkSettings

// Output that nobody reads must not end the test before the windows are back.
signal(SIGPIPE, SIG_IGN)

let command: ParkingCommand
do {
    command = try ParkingCommand(Array(CommandLine.arguments.dropFirst()))
} catch {
    say("parktest: \(error)\n\(ParkingCommand.usage)", to: STDERR_FILENO)
    exit(2)
}

// omnipark-check starts it too, with its own settings.
let file = SettingsFile.fromStarter()
if let answer = ParkingReport.withoutMac(command, settings: file) {
    say(answer.text, to: command == .settings ? STDOUT_FILENO : STDERR_FILENO)
    exit(answer.status)
}

let stop = StopRequest()
let mac = RunningParkingMac(stop: stop, settings: file.settings)
if command == .restore {
    // Ctrl-C ends this at once. The saved positions stay, so it can be run again.
    let report = ParkingRestore(on: mac, settings: file).run()
    sayLast(report.text, to: report.isRefusal ? STDERR_FILENO : STDOUT_FILENO)
    exit(report.status)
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
sayLast(report.text, to: report.isRefusal ? STDERR_FILENO : STDOUT_FILENO)
exit(report.status)
