import CheckCore
import Foundation
import OmniparkSettings

let usage = """
    Usage: omnipark-check rescue [--fullscreen]
           omnipark-check many [--windows NUMBER] [--keep-open]
           omnipark-check save
           omnipark-check compare
      rescue   open and lose test windows, run gather-windows and judge the result
      many     open many test windows, and run gather-windows and parktest apps --all with them
      save     remember where every window is
      compare  name each application with a window that moved since save
      --windows    how many test windows, 4 to 200 (200 without this option)
      --keep-open  leave the test windows open after the check until Ctrl-C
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
var manyOptions: ManyOptions?
if arguments.first == "many" {
    do { manyOptions = try ManyOptions(Array(arguments.dropFirst())) } catch {
        cannotRun("expected other options: \(error)\n\(usage)")
    }
} else if ![["rescue"], ["rescue", "--fullscreen"], ["save"], ["compare"]].contains(arguments) {
    cannotRun("expected rescue, many, save or compare\n\(usage)")
}
let file = SettingsFile()
if let problem = file.problem {
    cannotRun("\(problem)\nRun parktest settings to see every setting. Nothing was opened, moved or saved.")
}

let missing = "gather-windows, parktest or the test applications are missing. Run make apps, and build the package"

switch arguments {
case _ where manyOptions != nil:
    // Ctrl-Z would leave the test windows open, and nobody would watch parktest.
    signal(SIGTSTP, SIG_IGN)
    let children = Children(file.settings)
    let settings = file.settings
    let signals = stopOnSignals(
        children, signals: [SIGINT, SIGTERM, SIGHUP, SIGQUIT],
        waitFirst: {
            waitForOthers(
                children, pause: settings.time(.checkPauseBetweenWindowLists), running: { processes(named: "parktest") }
            ) {
                show(
                    "parktest still runs in another window and can still hold windows. Press Ctrl-C there. The test windows "
                        + "stay open until it has ended, and then this check ends by itself.")
            }
        }
    ) {
        // The check compares the places and reports. This is only for one that does not get that far.
        Thread.sleep(forTimeInterval: file.settings.time(.checkStopEnds).inSeconds)
        FileHandle.standardError.write(Data("Stopped. The test windows are closed.\n".utf8))
        _exit(2)
    }
    guard let manyOptions, let desk = MacDesk(children: children, settings: file.settings, withParktest: true)
    else { cannotRun(missing) }
    let marker = "marker\(UInt32.random(in: 0x1000_0000...UInt32.max))"
    let report = ManyCheck.run(on: desk, options: manyOptions, marker: marker, settings: file.settings)
    withExtendedLifetime(signals) { finish(report) }

case ["rescue"], ["rescue", "--fullscreen"]:
    let children = Children(file.settings)
    let signals = stopOnSignals(children) {
        FileHandle.standardError.write(Data("Stopped. The test windows are closed.\n".utf8))
        _exit(2)
    }
    guard let desk = MacDesk(children: children, settings: file.settings) else {
        cannotRun(missing)
    }
    let marker = "marker\(UInt32.random(in: 0x1000_0000...UInt32.max))"
    let report = RescueCheck.run(on: desk, withFullscreen: arguments.count == 2, marker: marker, settings: file.settings)
    withExtendedLifetime(signals) {
        // A check that was cut short has no result. stopOnSignals ends the command.
        if children.areStopped { Thread.sleep(forTimeInterval: file.settings.time(.checkStopEnds).inSeconds) }
        finish(report)
    }

case ["save"]:
    guard let windows = readWindows() else { cannotRun("macOS gave no window list") }
    do { try savedPositions().save(windows) } catch { cannotRun("the positions could not be saved") }
    print("Saved. Run omnipark-check compare to see what moved, which also deletes the saved positions.")

default:
    do {
        var status: Int32 = 0
        try savedPositions().compare(with: readWindows) { report in
            status = report.status
            let isShown = show(report.lines.joined(separator: "\n"))
            if !isShown {
                show("omnipark-check: the result could not be shown. The saved positions are kept", on: .standardError)
            }
            return isShown
        }
        exit(status)
    } catch .nothingSaved {
        cannotRun("nothing was saved. Run omnipark-check save first")
    } catch .noWindowList {
        cannotRun("macOS gave no window list. The saved positions are kept, so run this again")
    } catch {
        cannotRun("the saved positions could not be read, and are kept until the next omnipark-check save")
    }
}
