import Foundation
import TestAppCore

// Usage: WatchdogProbe LIMIT-IN-SECONDS. The main thread stays frozen for a minute.
let parent = getppid()
let limit = CommandLine.arguments.dropFirst().first.flatMap { Int($0) } ?? 30
startWatchdog(ClosingRule(parent: parent, limit: .seconds(limit)))
print(getpid())
fflush(nil)
blockThisThread(for: .seconds(60))
exit(3)
