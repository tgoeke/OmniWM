import AppKit
import OmniSpaceParkSettings
import TestAppCore

let parent = getppid()

// A script may stop reading the output. Writing to it must not end the application.
signal(SIGPIPE, SIG_IGN)

func say(_ line: String, to descriptor: Int32 = STDOUT_FILENO) {
    let bytes = Array((line + "\n").utf8)
    _ = write(descriptor, bytes, bytes.count)
}

func refuse(_ reason: String) -> Never {
    say(reason, to: STDERR_FILENO)
    exit(2)
}

guard let kind = Bundle.main.bundleIdentifier.flatMap(TestAppKind.init(bundleID:)) else {
    refuse("ospark-testapp: use one of the four applications that Scripts/make-test-apps.sh builds")
}

let file = SettingsFile.fromStarter()
let settings = file.settings

let options: Options
do {
    options = try Options(kind: kind, arguments: Array(CommandLine.arguments.dropFirst()),
        longestRun: settings.count(.testAppsLongestRun))
} catch {
    refuse("\(kind.name): \(error)\n\(kind.usage)")
}

// Process 1 adopts every process whose parent has ended, and starts what `open` opens.
guard parent != 1 else {
    refuse("\(kind.name): start the program inside the application directly, not with open or Finder")
}

// Without this, App Nap could slow the watchdog down.
let activity = ProcessInfo.processInfo.beginActivity(
    options: .userInitiatedAllowingIdleSystemSleep, reason: "Close on time")
startWatchdog(
    ClosingRule(parent: parent, limit: .seconds(options.closeAfterSeconds)),
    pause: settings.time(.testAppsPauseBetweenParentChecks))

// After the watchdog has started, because this waits if nobody reads it.
if let problem = file.problem { say(problem + "\nThe defaults are used.", to: STDERR_FILENO) }

// These last only while the application runs. They stop AppKit from saving its state
// and from opening the options as documents.
UserDefaults.standard.register(defaults: [
    "NSQuitAlwaysKeepsWindows": false,
    "ApplePersistenceIgnoreState": true,
    "NSTreatUnknownArgumentsAsOpen": "NO",
])

// Before the window, which TestApp creates.
let application = NSApplication.shared
let testApp = TestApp(kind: kind, options: options, settings: settings)
application.delegate = testApp
application.run()
