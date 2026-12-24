import Foundation
import OmniparkCore
import OmniparkMac

// Output that nobody reads must not end the test before the windows are back.
signal(SIGPIPE, SIG_IGN)

let command: ParkingCommand
do {
    command = try ParkingCommand(Array(CommandLine.arguments.dropFirst()))
} catch {
    say("parktest: \(error)\n\(ParkingCommand.usage)", to: STDERR_FILENO)
    exit(2)
}

let stop = StopRequest()
let mac = RunningParkingMac(stop: stop)
if command == .restore {
    // Ctrl-C ends this at once. The saved positions stay, so it can be run again.
    let report = ParkingRestore(on: mac).run()
    say(report.text, to: report.isRefusal ? STDERR_FILENO : STDOUT_FILENO)
    exit(report.status)
}
guard let test = ParkingTest(command, on: mac) else {
    let plan = ParkingReport.plan(on: mac)
    say(plan.text, to: plan.isRefusal ? STDERR_FILENO : STDOUT_FILENO)
    exit(plan.status)
}

// Ctrl-Z would leave the windows hidden.
signal(SIGTSTP, SIG_IGN)
let signals = stop.listen { say("Stopping. The windows return or close first, and then the parking display is removed.", to: STDERR_FILENO) }
let report = withExtendedLifetime(signals) { test.run() }
say(report.text, to: report.isRefusal ? STDERR_FILENO : STDOUT_FILENO)
exit(report.status)
