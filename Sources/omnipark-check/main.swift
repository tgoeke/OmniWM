import CheckCore
import Foundation

let usage = """
    Usage: omnipark-check rescue [--fullscreen]
           omnipark-check save
           omnipark-check compare
      rescue   open and lose test windows, run gather-windows and judge the result
      save     remember where every window is
      compare  name each application with a window that moved since save
    """

func finish(_ report: CheckReport) -> Never {
    print(report.lines.joined(separator: "\n"))
    exit(report.status)
}

func cannotRun(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("omnipark-check: \(reason)\n".utf8))
    exit(2)
}

/// Does not depend on TMPDIR, which can differ between two terminals.
func savedPositions() -> SavedPositions {
    var folder = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard confstr(_CS_DARWIN_USER_TEMP_DIR, &folder, folder.count) > 0 else {
        cannotRun("macOS gave no folder for temporary files")
    }
    let path = String(decoding: folder.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    return SavedPositions(path: path + "/omnipark-check-positions.json")
}

// Output that nobody reads must not hide the exit status.
signal(SIGPIPE, SIG_IGN)

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments {
case ["rescue"], ["rescue", "--fullscreen"]:
    let children = Children()
    let signals = stopOnSignals(children) {
        FileHandle.standardError.write(Data("Stopped. The test windows are closed.\n".utf8))
        _exit(2)
    }
    guard let desk = MacDesk(children: children) else {
        cannotRun("gather-windows or the test applications are missing. Run make apps, and build the package")
    }
    let marker = "marker\(UInt32.random(in: 0x1000_0000...UInt32.max))"
    let report = RescueCheck.run(on: desk, withFullscreen: arguments.count == 2, marker: marker)
    withExtendedLifetime(signals) {
        // A check that was cut short has no result. stopOnSignals ends the command.
        if children.areStopped { sleep(10) }
        finish(report)
    }

case ["save"]:
    guard let windows = readWindows() else { cannotRun("macOS gave no window list") }
    do { try savedPositions().save(windows) } catch { cannotRun("the positions could not be saved") }
    print("Saved. Run omnipark-check compare to see what moved, which also deletes the saved positions.")

case ["compare"]:
    let saved: [Window]?
    do { saved = try savedPositions().take() } catch { cannotRun("the saved positions could not be read") }
    guard let saved else { cannotRun("nothing was saved. Run omnipark-check save first") }
    guard let windows = readWindows() else { cannotRun("macOS gave no window list") }
    finish(Comparison(before: saved, after: windows).report)

default:
    cannotRun("expected rescue, save or compare\n\(usage)")
}
