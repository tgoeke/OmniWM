import Foundation
import TestAppCore

// Usage: WatchdogProbe LIMIT PAUSE, in seconds. The main thread stays frozen for a minute.
let parent = getppid()
let numbers = CommandLine.arguments.dropFirst().compactMap { Double($0) }
startWatchdog(ClosingRule(parent: parent, limit: .seconds(numbers[0])), pause: .seconds(numbers[1]))
print(getpid())
fflush(nil)
blockThisThread(for: .seconds(60), pause: .milliseconds(20))
exit(3)
