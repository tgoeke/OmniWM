import CoreGraphics
import Foundation
import OmniSpaceParkCore
import OmniSpaceParkMac

// Usage: LogProbe HOME REQUESTS. Asks an invented window to move, writes the log in the folder HOME, and never gets
// an answer to the last request. The test then ends it with a signal. With 0 requests, it sends itself Ctrl-C and ends
// normally at the same time, and its disk is slow.
let arguments = CommandLine.arguments
guard arguments.count == 3, let requests = Int(arguments[2]), LogFolder.standard.path.hasPrefix(arguments[1]) else {
    print("wrong folder: \(LogFolder.standard.path)")
    exit(2)
}

struct InventedMac: Mac {
    let requests: Int
    let file: LogFile
    let isTrusted = true
    let terminalName: String? = nil
    let displays: [Display] = []
    let applications: [Application] = []
    func isRunning(_ application: Application) -> Bool { true }
    func windows(of application: Application) throws(NoAnswer) -> [AppWindow] { [] }
    func number(of window: Int) -> Int? { nil }
    func listedWindows() -> [ListedWindow]? { nil }
    func offScreenWindows() -> [OffScreenWindow]? { nil }
    func displaysHaveChanged() -> Bool { false }
    func isHidden(_ application: Application) throws(NoAnswer) -> Bool { false }
    func look(at window: Int, inHiddenApplication: Bool) throws(NoAnswer) -> AppWindow? { nil }
    func frame(of window: Int) throws(NoAnswer) -> CGRect? { nil }
    func setSize(_ size: CGSize, of window: Int) throws(NoAnswer) {}
    func setPosition(_ position: CGPoint, of window: Int) throws(NoAnswer) {
        guard Int(position.x) == requests else { return }
        // As if the application took longer than the disk.
        file.catchUp()
        print("waiting")
        fflush(nil)
        while true { pause() }
    }
}

/// Needs longer for the last line than the run needs to end.
struct SlowLog: LogWriter {
    let file: LogFile
    func write(_ text: String) { file.write(text) }
    func catchUp() { file.catchUp() }
    func close() -> String? {
        usleep(300_000)
        return file.close()
    }
}

let file = LogFile(tool: "parktest", patience: .seconds(5))
let log = RunLog("probe", pid: getpid(), to: SlowLog(file: file), start: Date())
let interruptions = logInterruptions(in: log)
let mac = LoggedMac(InventedMac(requests: requests, file: file), log: log, start: .now) { nil }
if requests == 0 {
    kill(getpid(), SIGINT)
    while !log.wasInterrupted { usleep(1000) }
    _ = log.end("one", status: 0)
    exit(0)
}
for number in 1...requests { try mac.setPosition(CGPoint(x: number, y: 0), of: 1) }
