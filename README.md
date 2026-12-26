# omnipark

Small tools for windows that are out of reach, and the test applications used to check them. There are the rescue command, `gather-windows`, the parking test, `parktest`, the check command, `omnipark-check`, and the test applications. Each run of the first two leaves a [log](#logs).

Needs macOS 27 on Apple silicon and Xcode 27.3. Building downloads and installs nothing. License: MIT.

The first versions of `gather-windows` and `parktest` were deleted on December 24, 2026, because they were written without approved stories. Do not restore or copy them from the Git history.

## Build and Test

```sh
make check
```

This builds everything, treats warnings as errors and runs every test that needs no window. No window opens or moves, and no display is created. The scripts start each program through `Scripts/without-windows.sh`, where macOS refuses it every contact with other programs. So even a broken option cannot move a window. It also means that `gather-windows` says there that it needs the permission. Whether it finds real windows is shown by `omnipark-check rescue`. The applications are written to `.build/test-apps`. Use `make apps` to build only those.

## Settings

Every wait and timeout is a setting, and so are three counts: the moves of a fight, and two for how a test window settles. Without a file, every tool uses the defaults. To change some, write only those in `~/.config/omnipark/settings.json`. For example, to give a slow monitor 30 seconds after sleep:

```json
{ "parking.displayMissingAfterSleep": 30 }
```

Times are in seconds, and decimals are accepted. The next run uses the file. Nothing has to be built again. A run reads it once, at the start, and passes the settings on to the programs that it starts, so a change during a run counts from the next one. No tool creates or changes it.

`parktest settings` lists every setting with its value, default, accepted values and purpose, marks the changed ones and names the file. It changes nothing, and gives exit status `2` if the file has a mistake.

- **A mistake in the file:** the output names each one and what is accepted. `parktest` and `omnipark-check` then open and move nothing, and exit with `2`. `gather-windows` and `parktest restore` say what is wrong and continue with **all** of the defaults. `gather-windows` says it after the rescue. So do the test applications.
- **Times that depend on each other** are checked together. For example, `rescue.reading` must end before `rescue.moving` does. For a longer rescue you therefore change several times: `rescue.moving`, `rescue.whole`, `rescue.macOSDoesNotAnswer`, `check.rescueTime` and `check.timeFrozen`. The output says which one is next. After sleep, `parking.displayMissingAfterSleep` and one look must fit into `parking.longestWaitAfterSleep`. Leave more room than that, because the time starts again each time a display changes.
- **Results:** `parktest`, `omnipark-check rescue` and `omnipark-check many` end their results with each changed setting that they use, so that recorded results can be compared.
- **`--hold`** wins over `parking.timeHidden`.
- **The file must be** an ordinary file or a link to one, UTF-8 text and at most 100,000 bytes. A tool waits one second for it at most.

The times in the rest of this document are the defaults.

### `parking`: `parktest`

| Name | Default | Accepts | What It Is For |
| --- | --- | --- | --- |
| `parking.timeHidden` | 20 s | 1 to 3600 s | How long own and apps keep windows hidden. The option --hold wins |
| `parking.steadyAfterSleep` | 5 s | 1 to 60 s | After sleep, how long the displays must be unchanged |
| `parking.displayMissingAfterSleep` | 15 s | 1 to 300 s | The same if a display is missing or has moved |
| `parking.longestWaitAfterSleep` | 120 s | 10 to 1800 s | The longest wait for steady displays after sleep and in restore |
| `parking.displayAppears` | 10 s | 1 to 120 s | For the parking display to appear, and for each change of its place |
| `parking.displayDisappears` | 15 s | 1 to 120 s | For the parking display to disappear. The first time can be slow |
| `parking.displaysSettle` | 1 s | 0.5 to 10 s | How long displays must be unchanged after the parking display was changed |
| `parking.displaysGoBack` | 5 s | 1 to 120 s | For macOS to return the physical displays by itself, or to list the displays again |
| `parking.request` | 5 s | 0.1 to 30 s | For an application to answer one request of parktest. One can be slow while a game is in front |
| `parking.windowArrives` | 1 s | 0.25 to 10 s | For a window to arrive after a move. After that, it was refused or comes too late |
| `parking.windowsReturn` | 10 s | 2 to 120 s | For all windows to return, if an application does not answer |
| `parking.windowsMoveLate` | 6 s | 0.5 to 60 s | After the parking display is gone, for macOS to move windows that reach past an edge |
| `parking.selfMoves` | 5 | 2 to 100, whole numbers only | How often a window may move away by itself after it was back. Then it is left there |
| `parking.fightTime` | 10 s | 1 to 300 s | The longest fight in fights-back |
| `parking.fightMoves` | 10 | 1 to 100, whole numbers only | The most moves in fights-back |
| `parking.testAppOpens` | 10 s | 1 to 120 s | For a test application to open its window |
| `parking.testAppQuits` | 5 s | 0.5 to 120 s | For a test application to quit normally in reopens |
| `parking.testAppCloses` | 2 s | 0.5 to 30 s | For a test application to end after it was closed by force |
| `parking.testAppRests` | 1 s | 0.1 to 60 s | In reopens, how long the window is watched before quitting and after opening |
| `parking.testAppLastOutput` | 0.2 s | 0.05 to 5 s | In fights-back, for the last count of Test Fighter to arrive |
| `parking.ownWindowsAppear` | 0.5 s | 0.1 to 10 s | For the test windows of own to appear |
| `parking.pauseBetweenLooks` | 0.05 s | 0.01 to 0.25 s | Between two looks at displays and windows |
| `parking.pauseBetweenTrialLooks` | 0.02 s | 0.01 to 0.25 s | The same in fights-back and reopens, where moves are timed |
| `parking.pauseBetweenReturns` | 0.2 s | 0.05 to 1 s | Between two attempts to return windows |
| `parking.pauseBeforeLastLook` | 0.4 s | 0.05 to 1 s | Before the last look at returned windows, because some change a moment later |
| `parking.log` | 0.5 s | 0.05 to 5 s | The longest that writing the log may hold up a run in all, and once more at its end |

### `rescue`: `gather-windows`

| Name | Default | Accepts | What It Is For |
| --- | --- | --- | --- |
| `rescue.request` | 1 s | 0.1 to 5 s | For an application to answer one request. omnipark-check uses it too |
| `rescue.reading` | 4 s | 0.5 to 20 s | From the start until the windows of every application are read |
| `rescue.moving` | 7.5 s | 1 to 24 s | From the start until the last window is moved |
| `rescue.whole` | 8 s | 1.5 to 25 s | From the start until the end |
| `rescue.pauseBeforeLastLook` | 0.4 s | 0.05 to 5 s | Before the last look at moved windows, because some go back a moment later |
| `rescue.lastWindowList` | 0.5 s | 0.1 to 5 s | The least time for a window list from macOS, even if the rest is used up |
| `rescue.macOSDoesNotAnswer` | 9.5 s | 2 to 27 s | From the start until the command gives up because macOS itself does not answer |
| `rescue.log` | 0.2 s | 0.01 to 1 s | The longest that writing the log may hold up a rescue in all, and once more at its end |

### `check`: `omnipark-check`

| Name | Default | Accepts | What It Is For |
| --- | --- | --- | --- |
| `check.rescueTime` | 10 s | 2.5 to 28 s | The longest time that a rescue may take |
| `check.timeFrozen` | 45 s | 6 to 60 s, whole numbers only | How long the frozen test application does not answer |
| `check.testWindowOpens` | 10 s | 1 to 120 s | For a test window to open |
| `check.windowComesIntoView` | 1 s | 0.1 to 10 s | For macOS to list a new test window as in view |
| `check.windowLeavesView` | 3 s | 0.1 to 30 s | For a minimized or hidden test window to leave the view |
| `check.windowCloses` | 2 s | 0.5 to 30 s | For macOS to stop listing a closed test window |
| `check.fullscreenCloses` | 1.5 s | 0.5 to 30 s | For the display to go back after the fullscreen window has closed |
| `check.programEnds` | 2 s | 0.5 to 10 s | For a program to end after it was stopped by force |
| `check.lastOutput` | 1 s | 0.1 to 10 s | For the last output of a program that has ended |
| `check.stopEnds` | 10 s | 1 to 60 s | After Ctrl-C, for the test windows to close |
| `check.pauseAfterRescue` | 0.5 s | 0.1 to 5 s | After each run of gather-windows, because a window can still be moving |
| `check.pauseBetweenLooks` | 0.05 s | 0.01 to 0.25 s | Between two looks at a test window that opens |
| `check.pauseBetweenWindowLists` | 0.1 s | 0.01 to 0.25 s | Between two looks at the window list after closing a test window, and all through many |
| `check.manyWindowsOpen` | 60 s | 5 to 600 s | In many, for all test windows to open |
| `check.manyWindowsMove` | 10 s | 1 to 120 s | In many, for all test windows to arrive after the check has moved them |
| `check.parktestTime` | 600 s | 30 to 3000 s | In many, how long parktest may take besides parking.timeHidden. Then it is asked to stop |
| `check.parktestStops` | 300 s | 1 to 1800 s | In many, for parktest to end after it was asked to stop, also with Ctrl-C. Then, and each time this has passed again, many says what is pending and goes on waiting |
| `check.memoryAnswer` | 2 s | 0.5 to 30 s | In many, for macOS to say how much memory its window system uses |

### `testApps`: Test applications

| Name | Default | Accepts | What It Is For |
| --- | --- | --- | --- |
| `testApps.pauseBetweenLooks` | 0.1 s | 0.02 to 1 s | Between two looks of a test application at its own new window |
| `testApps.equalLooks` | 5 | 2 to 50, whole numbers only | Equal looks in a row after which the window has settled |
| `testApps.mostLooks` | 20 | 2 to 100, whole numbers only | The most looks while the window settles |
| `testApps.stateChanges` | 5 s | 0.5 to 60 s | For the window to be minimized, hidden or fullscreen |
| `testApps.pauseBeforeFightingBack` | 0.15 s | 0.05 to 2 s | Before Test Fighter moves its window back |
| `testApps.pauseBeforeFreezing` | 0.5 s | 0.1 to 10 s | Before Test Frozen stops answering, so that its window appears completely |
| `testApps.pauseWhileFrozen` | 0.02 s | 0.01 to 0.25 s | Between two looks at the clock while Test Frozen is frozen |
| `testApps.pauseBetweenParentChecks` | 0.25 s | 0.05 to 1 s | Between two looks at whether the program that started it still runs |
| `testApps.longestRun` | 4200 s | 3900 to 86400 s, whole numbers only | After this time a test application closes itself |

`OmniparkSettings` has the list, and reads and checks the file. A test fails if this table differs from the code, or if a fixed wait is added to it.

## Install and Remove

`gather-windows` and `parktest` are installed together, because `parktest` needs `gather-windows` in the same folder:

```sh
xcrun swift build -c release
mkdir -p ~/.local/bin
cp .build/release/gather-windows .build/release/parktest ~/.local/bin/
```

That folder must be in your `PATH`. Repeat this after an update. Nothing starts at login or stays running.

`fights-back` and `reopens` do not work from there, because the test applications they need are not installed. Run them as `.build/release/parktest` after `make apps`.

To remove the commands, first run `parktest restore`, even if no test was killed. A test that ended normally can also have left a window that did not return. Go on only when the exit status is `0`. If windows are still saved, removing `parktest` would leave no command to return them. Then:

```sh
rm ~/.local/bin/gather-windows ~/.local/bin/parktest
```

They can leave three things behind: your settings in `~/.config/omnipark`, the folder `~/Library/Application Support/omnipark`, and the logs in `~/Library/Logs/omnipark`. You can delete the logs at any time, and the other two once `parktest restore` has ended with `0`. Before that, do not delete `parktest-positions.json` in that folder: it is the only record of where your windows were.

## Logs

Each run of `parktest` and `gather-windows` that can move a window writes a text file in `~/Library/Logs/omnipark`. The log is always on, because a rare problem cannot be repeated to order. If something looked wrong, print the last one:

```sh
parktest log
```

It changes nothing. The first line is the path of the file, and older logs are beside it. The last one is the one that was made last, even if the clock was set back meanwhile. After a `parktest` that was killed and then `parktest restore`, that is the log of `restore`. The log of the killed run is the newest one before it in the folder, with `-parktest-` in its name: open that file itself. The name of a file has the start time in UTC, the command and its process number. The times inside are local.

- **What is in it:** everything that the run printed, and its exit status. For each request to a window, it has the application, the number that macOS gives the window, the time, how long the application took, and the places before and after. It also has changes of the displays, sleep, and for `parktest` changes to another Space.
- **Known rare cases:** a line with `KNOWN CASE` and its number for each case of `parktest` that happened. If the log cannot prove it, the line says "could have happened". See [Known Rare Cases](#known-rare-cases). The line `No known case was seen.` means that none was found.
- **What is never in it:** window titles, document names, which key you pressed and where you clicked. A click or a key press is only a time, to the second, and there is one line at most for each second. While an application takes long to answer a request, only the last click or key press of that time gets a line. The logs stay on this Mac, and only your account can read them.
- **No log:** `plan`, `settings`, `log` and `--dry-run` move nothing and leave none. Nor does a run that a bad option or, for `parktest`, a mistake in the settings file stops at once.
- **After Ctrl-C** during `restore` or `gather-windows`, which ends them at once, the last line says that the run was interrupted. There is no result, and the saved positions stay as they were. If Ctrl-C comes when `restore` is already updating them, it comes too late: the run ends normally, with its result. The cases 1, 2 and 6 are only found at the end of a run, so such a log does not name them.
- **After `kill -9` or a crash,** the log ends without a result or such a line. The run hands each line to macOS without waiting before a request, and waits for the disk only after the answer. So the log has everything up to that moment, except perhaps the lines of the last instant. If the disk was slow or did not answer, more can be missing, also requests that did move a window. Only a second program could prevent that.
- **If a log cannot be written,** the run goes on as usual, and one line after the result says so. That is also so if you made the folder read-only. A slow disk holds up a run only for the time in `parking.log` or `rescue.log`, and never between the last check and a request to move a window. From then on, nothing waits for the disk.
- **50 logs are kept.** Each new one deletes the oldest beyond that. Every log starts with `omnipark log 5e0c8a41:`. A file without that or with another name is never deleted, and `parktest log` does not print it. Other files in the folder are left alone.

To remove the logs:

```sh
rm -r ~/Library/Logs/omnipark
```

`RunLog` in `OmniparkCore` takes the events and writes them, and `KnownCases` finds the cases among them. It shares nothing with the code that moves windows. `LoggedParkingMac` and `LoggedMac` stand between that code and macOS, and pass every request on unchanged. `LogFile` and `LogFolder` in `OmniparkMac` write and delete the files.

## Rescue Command

`gather-windows` brings windows that are out of reach back to the main display. It works without OmniWM and runs once. It saves nothing but its [log](#logs).

```sh
xcrun swift build -c release --product gather-windows
.build/release/gather-windows --dry-run
.build/release/gather-windows
```

| Option | What It Does |
| --- | --- |
| None | Moves the windows that are out of reach |
| `--all` | Moves every ordinary window that is not already wholly on the main display. If there is no room left, one window can completely cover another |
| `--dry-run` | Lists how many windows of each application would move, and moves nothing |
| `--force` | Runs even if OmniWM or OmniWM Dev is running |

A window is out of reach if no display shows a piece of it at least 100 by 100 points, not counting the area behind the menu bar and the Dock. If the window is narrower or shorter than that, its full width or height must show. Our own parking display does not count. Every other display does, including an iPad.

- **Size:** windows keep their size unless they are too large for the display. Each one is offset from the ones before while there is room, so that a piece of every title bar stays in view. One that is as high as the display is moved only to the side, and one that is as wide only down. A rescued window can still end up completely over another one, for example if it fills the display or if you run the command twice: drag the front one away. If a window does not become wholly visible at that size, the command names its application and ends with status `1`. A size may differ by 20 points, because a terminal, for example, rounds it to whole characters.
- **Order:** no window is raised, so a rescued window can be behind another one.
- **Skipped:** minimized windows, fullscreen windows and windows of hidden applications are counted and left alone. Dialogs and panels are never moved. If one is out of reach, the command names the application and ends with status `1`.
- **Changes during the run:** just before each move, the command reads the window again. It leaves the window alone if it is in view again, minimized, fullscreen or in a hidden application. Whether an application is hidden is asked only once, before the first of its windows is moved. If you take a window to another place while the command moves it, it stays there. If you also resize it, the output says that it has the wrong size. If you only resize it and leave its top left corner in place, the command cannot tell that from an application that changed the size, and sets its own size again. So do not touch a rescued window until the command ends, above all with a longer `rescue.pauseBeforeLastLook`. If the command sees that a display was connected, disconnected or moved, it moves and resizes no more windows, even if the display is back a moment later. The output then says to run the command again.
- **A window that goes back:** the command looks once more after 0.4 seconds (`rescue.pauseBeforeLastLook`). If it has to correct a size then, it waits that time again and looks once more, and does not correct it a second time. If the time runs out first, it says that it could not finish. It cannot notice a window that its application moves back later than that.
- **A window that gets lost during the run:** at the end, the command checks every open window again, also one that you just opened or that was minimized or hidden at the start. If one is out of reach, it names the application, says to run it again and ends with status `1`. It does not check an application that was opened during the run, and it does not notice a window that you show during the run if only the menu bar or the Dock covers it. With `--all`, it also does not notice a window that you show during the run and that is in reach but not wholly on the main display. Run the command again for those.
- **Other Spaces:** only the Spaces in view are checked. Switch to another Space and run the command again.
- **Frozen applications:** the command names them and rescues the rest. It takes about eight seconds at most. An application that freezes during a move can still carry it out later. The output says so. If a slow application has many windows, the time can run out before all are back or checked. Then run the command again, or raise `rescue.moving` and the limits above it.
- **Windows that an application does not report:** the command names the application. Quit it and open it again. A sheet is not reported either, but it follows its window. The command says when a window may be a sheet: bring the others back first. Windows are told apart by the number that macOS gives each one. If an application does not give the number in time, the command compares positions, and then a window at almost the same place as a lost one can hide it.
- **How those are found:** macOS keeps a list of all windows, also of tabs, closed windows, helper windows and windows on other Spaces. The command names a window only if macOS says that it is open on a Space in view, which it asks with private functions that only read. Without them, or if macOS refuses to say it of a window that may be lost, the command says that it could not check, and ends with status `1`. Two things cannot be told apart: a lost window and an open one that an application keeps out of view on purpose. And if macOS called a lost window closed, the command would miss it. Transparent windows and those smaller than 40 by 20 points are ignored.

The terminal needs the Accessibility permission. Without it, the command says which application to turn on in System Settings > Privacy & Security > Accessibility.

| Exit Status | Meaning |
| --- | --- |
| `0` | No window was found out of reach, or every one was moved and is wholly in view |
| `1` | A window, dialog or panel is still out of reach, or a window did not move or does not fit, `--dry-run` found one out of reach, the displays changed, or something could not be checked |
| `2` | The command could not run: a bad option, no permission, no visible display, or OmniWM is running |

The output has application names and counts only, never window titles.

`OmniparkCore` makes the decisions, `OmniparkMac` reads and moves windows, and `gather-windows` connects them. The tests use a fake Mac, so they move no real window.

## Parking Test

`parktest` tries a parking display: a display that exists only in software, where a hidden window leaves nothing in view. It hides windows there for 20 seconds, or longer with `--hold`, returns them and measures what happened. It is a trial, not a tool for daily use.

```sh
xcrun swift build -c release
.build/release/parktest plan
.build/release/parktest own
.build/release/parktest apps --apps "Notes,Finder"
.build/release/parktest apps --all
make apps
.build/release/parktest fights-back
.build/release/parktest reopens
.build/release/parktest restore
.build/release/parktest settings
.build/release/parktest log
```

| Command | What It Does |
| --- | --- |
| `plan` | Lists the physical displays and says where the parking display would go. It creates and changes nothing |
| `own` | Hides one test window of its own from each display. Needs no permission |
| `apps --apps "NAME,NAME"` | Hides the front window of each named application. Needs Accessibility |
| `apps --all` | Hides every ordinary window in view, except those of the terminal application that runs the command. Needs Accessibility |
| `fights-back` | Hides a test window that moves itself back, up to 10 times in 10 seconds. Needs Accessibility |
| `reopens` | Quits a test application while its window is hidden, and opens it again. Needs Accessibility |
| `restore` | Returns the windows that a killed `apps` left hidden. Needs Accessibility |
| `settings` | Lists every wait and timeout. See Settings above. It changes nothing |
| `log` | Prints the log of the last run of `parktest` or `gather-windows`. See [Logs](#logs). It changes nothing |

All but `plan`, `restore`, `settings` and `log` accept `--put-back`, which is explained below. `own` and `apps` also accept `--hold MINUTES`, a whole number from 1 to 60. The windows then stay hidden for that long, or until Ctrl-C. The time goes on while the Mac sleeps.

Save your work and quit OmniWM first. Do not touch the displays or the windows during a test, and pause between tests: creating many virtual displays in a short time came before a macOS crash on an earlier version. The screens may blink.

- **Physical displays:** every display except the parking display, including an iPad.
- **Two displays that macOS cannot tell apart:** if both have the same macOS identifier, `parktest` knows them only by their place. If one of them moves, it counts as disconnected, and as another display that was connected. `parktest` then never puts it back, and a window from it goes to the main display. If the second one is connected later, the first is still recognized as long as it stays in its place.
- **Names:** use the name that macOS shows in the menu bar, or the bundle ID. Capital letters do not matter. Visual Studio Code is called `Code`, and Brave is called `Brave Browser`. If a name is not open or fits more than one application, or an application has no ordinary window in view, `parktest` lists every problem and starts nothing.
- **`--all`:** minimized and fullscreen windows, dialogs, windows of hidden applications and windows on other Spaces stay where they are. The output counts, by application, the windows in view that it cannot hide, and those that show less than a usable piece on any display. If an application with a window in view does not answer, `parktest` names it and starts nothing.
- **The size:** the parking display is 1920 x 3900 points. macOS shortens a window that is higher than the display it is on, so the parking display is higher than any display it was tried with. A window keeps its width even if it is wider.
- **When the parking display goes:** macOS can move a window that lies across two physical displays, or reaches past the edge of one, wholly onto one display. It can also do so when the parking display is added. `parktest` returns such a window again, which you can see for a moment. macOS can move the window of a slow application seconds later, so if a window reaches past an edge, `parktest` watches for six more seconds (`parking.windowsMoveLate`), and again after sleep. Once a display has changed, or you click or press a key, it returns no window any more, because you may have moved it yourself. It still watches until the time is over. A window that was back and that you then move stays where you put it, also after sleep. A hidden window that moves then stays saved for `parktest restore`, and so does one that reached past an edge and moved while the parking display was added. macOS can also move a window that `parktest` did not choose, such as one of the terminal. Keep the terminal on one display, because such a window is neither returned nor reported.
- **The place:** the parking display touches the physical displays at one corner only. If macOS puts it anywhere else, the test stops before it hides a window.
- **Stopping:** press Ctrl-C once. Ctrl-C, an ordinary `kill`, a closed terminal window, an error, a changed display and an application that does not answer all end the same way: the windows return, and then the parking display is removed. If a window does not go back, or macOS does not say where it is, `parktest` keeps trying for about 10 seconds before it removes the display. An application that does not answer can make that longer, and the windows of the others return after its first request. If only some windows of an application do not answer, its others are still asked, for up to 10 seconds more. Ctrl-Z is ignored.
- **If macOS lists no displays:** no window is hidden and nothing is measured meanwhile. After five seconds, the test stops. If macOS lists none at the end either, no window counts as returned, and the places of the windows of `apps` stay saved.
- **Output that nobody reads**, such as a full pipe, does not keep the windows from returning. Only the result at the end waits for a reader, and Ctrl-C then ends the program.
- **`kill -9` or a crash:** nothing can return the windows at that moment. macOS should remove the parking display and undo its display changes, and did so when this was tested on December 25, 2026. Run `parktest restore`, then `gather-windows` if a window is still out of reach, then `parktest plan`.
- **Refusals:** nothing starts if OmniWM or another `parktest` is running, the windows of an earlier `apps` have not been restored, the positions cannot be saved, the settings file has a mistake, `gather-windows` is not in the same folder, macOS lacks a private function that is needed, or another display has the numbers of the parking display.

### Sleep

When the Mac wakes, displays can vanish and return for some seconds. `parktest` therefore judges and moves nothing until the displays have been unchanged for five seconds, or for 15 if one is missing or has moved, including the parking display. That holds even after Ctrl-C, which it carries out afterwards. The Mac can also run for some minutes with its screens off. That does not count as waking. Then it prints where each hidden window is.

- **Everything is as before:** the test goes on. Displays that were only missing for a moment are listed in the results, but do not change the exit status.
- **macOS removed the parking display:** the output says so, and where each window went. The windows return and the test ends. The display is not created again.
- **A physical display is not as it was:** the windows return and the test ends. A window goes to the main display if its own display is still missing, or if a part of its place was on a missing display. Its original place is then not saved any more.
- **The displays are not steady after two minutes:** the output says so. The windows return to the displays that are there, and the test ends.

`fights-back` and `reopens` measure times that sleep makes worthless, so they stop. So does any test if the Mac sleeps while the parking display is being added.

### After a Crash

Before a test creates its display, it saves the place of every window in `~/Library/Application Support/omnipark/parktest-positions.json`. If that fails, nothing moves. The file is deleted when every window is back or closed. A window that is minimized, on another Space or does not go back stays in it. So does a window whose place macOS does not give, unless it is closed, a window whose application never answered a request to return it, and every window if a display changes, the Mac sleeps or macOS lists no displays right at the end. A window that is not in its place and was not hidden yet stays in it too if it is out of reach, or if a display changed while the parking display was added or removed and the window is not wholly in view, or a display that showed a part of it was the one that changed. Any other window that was not hidden yet, such as one that you moved yourself or whose display you unplugged, is left where it is and does not stay in the file. While windows of `apps` are still in it, no other test starts. The windows of the other commands close with `parktest`, so what they saved is simply deleted.

Some windows move themselves, such as the one in which Finder shows the progress of copying. If a window was seen back in its place and then moved away without a request, five times (`parking.selfMoves`), `parktest` and `parktest restore` do not ask it to return any more. If it is wholly on the physical displays at the end, also across an edge between two, its place is removed from the file, so it does not hold up the next test. One line says where it was left: "Finder moved its window 4014 back by itself 5 times, so it was left there. It is in view at …". In `apps`, question 2 still says "no", with exit status `1`. If a part of it is out of view, its place stays saved. A window that never arrives, only changes its size or does not answer is not counted, nor is a move that comes with a change of the displays or a click. If the displays change meanwhile, the counting starts again.

`parktest restore` first waits until the displays have been unchanged for five seconds, or for 15 if they are not as they were saved. If that takes more than two minutes, it moves nothing and keeps the file. If the Mac sleeps meanwhile, the two minutes start again. It then says where it found each window, and returns it to its place and size. macOS can move a window that reaches past an edge a little later, so `restore` watches such windows until six seconds after its start (`parking.windowsMoveLate`), or after the parking display was last there. If you click or press a key while it watches, it moves none of them any more, but keeps their places saved. A window that was back and that you then move is left there, and its place stays saved. A window follows its display if that is somewhere else now, and goes to the main display if its own is not connected, or if its place would now show less of it or of its title bar than before. What the menu bar or the Dock covers does not count as shown. macOS does not say what they covered earlier. So if you change their settings or the resolution of the display before the window is back, it can go to the main display, or keep a place where the menu bar covers its title bar. `gather-windows --all` brings it out, but also brings every other ordinary window to the main display. The output names each display that is not where it was before the test, but `restore` never moves or creates a display.

- **Only the same window is moved:** its process must have the same number and the same start time, and must still list the window.
- **The window no longer exists:** it is removed from the file. The output names the application.
- **The window is minimized, or its application is hidden:** it stays in the file, even if it is in its place. If you hide it while it returns, `restore` stops correcting its place and size. Show it, and run `parktest restore` again.
- **macOS does not say where the window is:** it stays in the file. Run `parktest restore` again.
- **The application does not list the window:** it stays in the file, even if it is in its place, because it may be on another Space. Switch to that Space and run `parktest restore` again. Some applications also keep a window that you closed, and macOS does not tell the two apart. Then quit the application first. That can interrupt its work, such as copying in Finder.
- **The application does not answer, or the window does not go back:** it stays in the file. One window that does not answer does not keep the others of its application from returning. Run `parktest restore` again. If nothing else helps, quit the application first: its windows are then removed from the file. Quitting can interrupt its work, such as copying in Finder.
- **The window keeps moving itself**, as described above: if it is wholly on the displays, it is left there and removed from the file, and the exit status can still be `0`.
- **The file is damaged or from another version of `parktest`, or the Mac has restarted since:** no window moves. The file is renamed to `parktest-positions-unusable.json`, and the next test can start. You can delete it.
- **The permission is missing, or OmniWM or another `parktest` is running:** no window moves and the file is kept.

The file holds the name, position and size of each physical display with the identifier that macOS gives it. For each window it holds the application, process number, start time of the process, window number, position and size. It also has the command, the time and a code that macOS makes at each start. It never holds a title, and only your account can read it.

| Exit Status of `restore` | Meaning |
| --- | --- |
| `0` | Every window is back, or was left in view because it kept moving itself, and every display is where it was, or there was nothing to restore |
| `1` | A window is not back, a display is not where it was, or the file could not be deleted |
| `2` | Nothing was moved: the file is useless, or `restore` could not run |

### If macOS Moves a Display

`parktest` never saves a display setting, and never changes a resolution or refresh rate. Without `--put-back`, it never sets the position of a physical display. If one moves because of the parking display, the test stops before it hides a window and reports the move.

Once every display is where it was, you can run the test again with `--put-back`. It returns a display to exactly where it was if it moves while `parktest` adds, places or removes its own display. If that fails, or if anything else stops the test while the parking display is added or placed, such as Ctrl-C, the parking display is removed and no display is put back any more. A change at any other time may be yours, and so may a new resolution, or a display that is connected or disconnected. The test then stops, and from that moment `parktest` sets no position of a physical display, even with `--put-back`.

macOS does not say who moved a display. `parktest` therefore puts nothing back if a mouse button or a key was used since it began to add or remove its display, because you may have moved the display yourself. Do not touch the mouse or the keyboard in that time if you want the put-back. It asks macOS only when the last click or key press was, never which key. **A limit remains:** a change without a click or a key press looks the same as one by macOS, for example a change by another program, or one that you made just before that moment and that macOS carries out late. `--put-back` can undo such a change, so do not rearrange displays during a test.

If the output says that a display is not where it was, correct it in System Settings > Displays before you run anything else. The output gives the original position.

The comparison at the end is not final if the parking display is still there, if macOS did not describe every display, or after a put-back. The output then says to run `parktest plan`.

### Awkward Applications

`fights-back` and `reopens` use Omnipark Test Fighter and Omnipark Test Reopener, which are described below. Each trial opens one test window in the middle of the main display. None of your windows is moved, and none of your applications is quit or opened. The steps for the parking display, `--put-back` and every refusal are the same as for `apps`. Nothing starts either if the test application was not built with `make apps`, or is already running.

- **`fights-back`** moves the window to the parking display again each time it has moved back. It stops after ten moves or ten seconds, whichever comes first. The output gives the time of each move and return, how often each side moved the window, as measured by `parktest` and as counted by Test Fighter, and where the window ended. A move **did not arrive in time** if the window stayed where it was for one second and Test Fighter counted nothing. macOS or the application refused it, or carried it out later. No measurement can tell these apart, so the output says of every move after it that it can be an earlier one, arriving late. A move is **undone** if Test Fighter counted a return. Times are measured by looking about 50 times a second.
- **`reopens`** hides the window, quits the application normally, so that it saves its position, and starts it again while the parking display is still there. The output says which display the window opened on, and whether a physical display showed any of it, from the moment when macOS first listed it until one second after the application reported it. If the window moved in that time, the output gives its first and its last place. Looks are about 0.02 seconds apart, so a shorter flash can be missed. If macOS listed the window too late, the output says what was not measured.

At the end, or after Ctrl-C or an error, the test application is closed first, and then the parking display is removed. `reopens` deletes the position that Test Reopener saved, and no other setting of it, before it starts and after it ends. If `parktest` itself is killed, the test application closes itself within two seconds. The saved position then stays until the next `reopens`, or until you delete it as shown under Test Applications.

These answers are measurements. A window that wins the fight, or opens in view, does not change the exit status.

### Results

For `own` and `apps`, the output answers three questions with measurements: did each window stay where it was put and keep its size, also on the way back, did it return to within 1 point of its place and size, and did each display stay where it was. It has application and display names, never window titles. A window whose display changed during the test goes where its display is now, or to the main display if its own is gone. If the display moves after the window is back, for example when the parking display is removed, the window counts as returned if it is at its original position and its own display still shows all of it. The output then says that this can be another place on that display.

The output also gives the name under which macOS listed the parking display. If macOS gave none to `parktest`, look for **OmniWM Parking** in System Settings > Displays during the test.

| Exit Status | Meaning |
| --- | --- |
| `0` | The test finished, and all three answers are yes. For `fights-back` and `reopens`: the trial finished with a measurement, and every display stayed where it was |
| `1` | A window or display did not do what it should, even if it was put back, or a test application could not be cleaned up |
| `2` | Nothing was started, or the test ended early or measured nothing, and nothing else went wrong. For `fights-back`, that includes an unknown place of the window at the end |

`OmniparkCore` holds the order of the steps and the report, `OmniparkMac` reads and changes the Mac, and `CVirtualDisplay` is the only code that touches the private display classes. In `OmniparkMac`, only `SavedFolder` writes the saved positions, and only `LogFile` and `LogFolder` write and delete logs. While windows are hidden, `parktest` looks at the displays and windows about 20 times a second. On the desk setup, that used about 2% of one processor core, measured without a parking display. For a long `--hold`, a larger `parking.pauseBetweenLooks` reduces it. The tests use a fake Mac with its own clocks, which stands in for the test applications, sleep and crashes too.

### Known Rare Cases

These were found in reviews and simulated, and have not been seen with real windows. No window is lost in any of them. If something looked wrong, run `parktest log`: the [log](#logs) of a run has a line `KNOWN CASE` for each case that happened or could have, also for those that the results do not show.

| # | What happens | How to recognize it |
| --- | --- | --- |
| 1 | Several windows of one application are stuck, and its healthy ones are not returned in time | The application is named under "Still saved", at least one of its windows has "The application did not answer", and the exit status is `1`. `parktest restore` returns the rest |
| 2 | An application moves its own window at about the time of a click or key press, so the window is left there | "It was back, and was then moved during a click or a key press", although you did not move it. Exit status `1` |
| 3 | You drag a window less than a second before the Mac sleeps, a display changes or you minimize the window, and it is moved back | **Not in the results**, which say "yes". The log says `KNOWN CASE 3`, with the place where you dragged it, and whether the window was then seen back in its place. It can miss a click or key press less than about 0.2 seconds before a sleep that macOS did not announce |
| 4 | A display is unplugged, or the Space changes, between two requests for one window, and the second is still sent | For a display: question 3 names it as "not listed by macOS" or changed, with exit status `1`. **A change of Space is not in the results.** The log says `KNOWN CASE 4` for both, but for a Space not with the windows of `parktest own`, which need no other application |
| 5 | A window came back too small and does not take its size at the first request | "On the way back, its size was …" or, from `restore`, "It did not go back, and is at …" with the smaller size. Exit status `1` |
| 6 | With very many windows, the watch for late moves reads each one several times a second | **Not in the results.** The log says `KNOWN CASE 6`, with the longest time in the whole run that one look at all windows took, if that was more than a tenth of `parking.windowsMoveLate` and more than `parking.pauseBetweenReturns`: 0.6 seconds by default |

## Check Command

`omnipark-check` measures what `gather-windows`, `parktest` and other commands really do to the windows. Build everything first, so that it checks the current code. It uses the `gather-windows` and `parktest` that were built beside it, not installed ones.

```sh
make apps
xcrun swift build -c release
.build/release/omnipark-check rescue
```

### Check a Rescue

`omnipark-check rescue` opens small test windows, loses some of them, runs `gather-windows` and prints one line for each criterion of story S1.03: passed, FAILED or not run, with the measurement. It should take about half a minute. Do not move, open or close windows while it runs, because the check cannot tell who did it and would report a failure. Ask the owner first.

Add `--fullscreen` to include a fullscreen test window. It covers a display for a few seconds and takes the keyboard focus.

It opens nothing and gives exit status `2` if:

- OmniWM, OmniWM Dev or a test application is running
- the terminal does not have Accessibility
- one of your own windows is out of reach, because the rescue would move it. This is checked again before each rescue, both in the macOS window list and with `gather-windows --dry-run`
- one of your own windows is wholly outside every display, even if macOS does not list it as on screen. Closed and minimized windows, windows of hidden applications, windows of applications without a Dock icon, transparent windows and windows smaller than 100 by 50 points are left out. The check asks macOS whether a window is open, with a private function that only reads. It does not matter which Space the window is on. If you cannot find such a window, quit its application and open it again
- `gather-windows --dry-run` names an application that did not answer, or that has a window it cannot move. Wait for that application or quit it first

If an application stops answering or the displays change later, the check ends early. The exit status is `2`, or `1` if a check had already failed. If the first `--dry-run` reports a problem without naming one, nothing opens and the exit status is `1`, because that is a fault in `gather-windows`.

No rescue runs after a `--dry-run` that could not run or did anything wrong: a wrong answer about the test windows, a changed window, a printed title or too much time. The check also ends as soon as one of your own windows was moved, resized, closed, hidden, shown or opened during a run. That includes a window that was minimized, in a hidden application or on another Space and is gone afterwards, if it is at least 100 by 50 points. Tabs, helper windows and closed windows that macOS still lists do not count, so before each run the check asks the applications which windows they have. If one with a Dock icon does not answer, the check ends with exit status `2`.

The counts of skipped windows are checked in every run while such test windows are open. If macOS does not leave a test window where a case needs it, for example wholly outside the displays, that criterion is reported as not run and the exit status is not `0`.

Ctrl-C closes the test windows and gives exit status `2`. If the command crashes or is killed, the test applications close themselves within two seconds.

### Check Many Windows

`omnipark-check many` tries `gather-windows` and `parktest` with up to 200 real test windows. It never ends `parktest` by force.

```sh
.build/release/omnipark-check many --windows 50
```

| Option | What It Does |
| --- | --- |
| `--windows NUMBER` | How many test windows to open, 4 to 200. Without it, 200 |
| `--keep-open` | Leaves the test windows open after the check until Ctrl-C, for the crash test |

1. Four test applications open their windows, and the check spreads them over all displays. If macOS does not list every one, it closes the others and ends with `2`.
2. It moves the test windows past the edge of the display furthest to the right and runs `gather-windows`, up to five times if one run is not enough. Before each run, `gather-windows --dry-run` must name no window but the test windows, or nothing is moved. Afterwards, every test window must be within reach at its size, and none of yours may have moved, small ones included.
3. It spreads them again and runs `parktest apps --all --put-back`. **Your own windows disappear too**, except those of the terminal application, and return after 20 seconds. Before that, the check finds out by itself which windows `parktest` must hide: the ordinary windows in view of every other application, but no dialogs or panels. It looks at the macOS window list about ten times a second. Every one of these windows must be hidden completely, for the whole time, and return to within 1 point of its place and size, ordinary ones that lie across two displays too. The only exception is a window of yours that `parktest` returned several times and that moved itself away each time, as the Finder window that shows copy progress can do: it is no failure if `parktest` says so with the number of that window, and it is wholly in view where `parktest` says. Criteria 3 and 5 then name it, with its old and new place and "moved itself, and is in view".
4. It closes the test windows and compares your windows and the displays with the start, before the first run of `gather-windows`. Each display must have its position, resolution and refresh rate again.

It prints one line for each criterion of story S1.09, with the times, the windows that did not return, and the memory of the macOS window system. Criterion 4 is the crash test below, and only appears with `--keep-open`. 7 is the order of the runs. If the check ends early, the parts that were completed keep their results. If `gather-windows` ended with `1` or something was wrong, its output follows, and so do the lines of `parktest` that report anything unusual. A display that macOS moved and `parktest` put back is listed there. That is no failure if it is back at the end. If macOS does not say how much memory it uses, the line says "not measured", and the criterion counts as not run. So does criterion 3 if the check could not look often enough to measure the times.

**If a window is not where it was,** the results give its application, window number and process, and its old and new place and size, for example `Notes, window 981 of process 4242: 100,100 800 x 600 to 103,100 800 x 600`. The first two numbers are the distance from the left and the top edge of the main display. The check never moves your windows itself. If `gather-windows` moved one, put it back by hand. If `parktest` did not return one, run `parktest restore`.

**Titles:** the check repeats only lines of the two tools that it knows, with names that come from macOS. Any other line could contain a title. It is counted but not shown, and criterion 8 is then not run. The logs of both tools have the whole output.

It opens nothing and ends with `2` for the same reasons as `rescue`, and if `parktest` has saved positions, macOS does not give the resolution of a display, a window of the terminal application is not wholly on one display, or the test applications could close themselves too early with your settings. `parktest` can still refuse to start later, for example because an application does not answer. The check shows its reason.

**To stop,** press Ctrl-C once. Hidden windows return first, which can take a minute or more with 200, and then the test windows close. If `parktest` takes longer than 10 minutes besides the time that windows stay hidden, the check asks it to stop in the same way. It never ends `parktest` by force and never ends before it. If `parktest` still runs five minutes after it was asked to stop, and every five minutes after that, the check says how many windows are still hidden, goes on waiting and keeps the test windows open. Another Ctrl-C gives the same answer at once. If nothing changes any more, run `pkill -9 -x parktest` in another window of the same terminal application, wait until the check has ended, and then run `parktest restore`.

#### Steps for the Runs with 50, 100 and 200 Windows

About ten minutes in all. Do not use the Mac during a run. The screens may blink.

1. Save your work, quit OmniWM, connect all displays, and leave fullscreen on each of them. Quit applications that often stop answering. Put every window of the terminal application wholly on one display: macOS can move one that lies across two or reaches past an edge, and `parktest` does not return it. The check refuses to start otherwise. Do the same with dialogs and floating panels of other applications, which `parktest` does not hide either. The check refuses to hide anything if one is not wholly on one display, and names it. Ordinary windows of other applications can stay as they are.
2. In this folder, build everything:

   ```sh
   make apps
   xcrun swift build -c release
   ```

3. Run `.build/release/parktest restore`. Go on if it says that there is nothing to restore.
4. Run `.build/release/omnipark-check many --windows 50`. Small windows appear on every display, gather on the main display, spread out again and disappear with yours. After 20 seconds, all return, and the test windows close.
5. Go on only if every numbered line begins with `passed`, the count at the end is `0 failed, 0 not run`, and your windows are where they were. Other lines can follow. On this desk, expect one under `parktest said:` that the U32J59x moved by 1920 points and was put back. That is no failure. Otherwise stop here and keep the output.
6. Do the same with `--windows 100`, and check the same things.
7. Do the same with 200 windows, and leave them open for the crash test: `.build/release/omnipark-check many --windows 200 --keep-open`. `gather-windows` may need more than one run. That is a result, not a failure. The results appear, and the test windows stay open.
8. Keep the output of every run. The results are saved nowhere else.

#### Steps for the Crash Test

Go on only if the run with 200 windows passed. The test windows close themselves 70 minutes after they opened, so do this soon.

1. Open two more windows of **the same terminal application**, and go to this folder in both. Put both wholly on one display, like every other window of the terminal application. Leave the first one alone. The windows of the terminal application stay in view.
2. In the second window, run `.build/release/parktest apps --all --hold 10 --put-back`. Wait until the first window says "All 200 test windows are hidden". If it does not within five minutes, stop as described below.
3. In the third window, run `pkill -9 -x parktest`. The parking display goes, and macOS puts the windows somewhere on the displays, many on top of each other. Wait until the first window says "The crash was seen". If it does not within ten seconds, go on, and criterion 4 will not be run.
4. In the third window, run `.build/release/parktest restore; echo "Exit status $?"`. Expect every window back in its place and exit status `0`. If it is not `0`, run the same command once more, and keep both outputs.
5. In the first window, press Ctrl-C. The test windows close, and the results appear again. Criterion 4 is the check's own measurement of the crash test, from the last look before Ctrl-C: "200 of 200 test windows were in their places before Ctrl-C". Each window is compared with its place just before step 2. It fails if a window was not hidden before the crash or is not back, and names it, or if `parktest` still has saved positions. It is not run, and the exit status is `2`, if the check saw no crash, macOS gave no window list at the last look, or the test windows closed too early. Criterion 5 also says whether your windows and the displays are as they were at the start.
6. If criterion 3 said that a window of yours moved itself, criterion 5 passes for it only if it is where it was just before step 2. If it is somewhere else but wholly in view, criterion 5 is not run, and names the window with both places, because the check does not see what `parktest restore` printed. Compare the new place with the line "moved its window … back by itself" from step 4, which must have the same window number. If they differ by more than 1 point, or step 4 printed no such line, count criterion 5 as failed and keep both outputs.

**To stop early, or if something goes wrong:** press Ctrl-C in the second window first, where `parktest` runs, and wait until your windows are back and it has ended. Only then press Ctrl-C in the first window. If you press it there too early, the check says that `parktest` still runs, and keeps the test windows open until it has ended. If a window is missing, run `.build/release/parktest restore`, then `.build/release/gather-windows`, and then `.build/release/parktest plan` to see the displays. Run `restore` before you press Ctrl-C if you want the test windows to return too.

### Check Another Command

```sh
.build/release/omnipark-check save
# Run the other command here.
.build/release/omnipark-check compare
```

`compare` names each application with a window that has another position or size, or says that none moved. Windows that were opened, closed, hidden or shown in between are listed, but do not count as moved. Test applications are listed separately and do not change the exit status. Panels and small windows are included. Menu bars and transparent windows are not. A low window as wide as the display and at its top left corner counts as a menu bar while it is hidden. Windows smaller than 100 by 50 points that were opened, closed, hidden or shown are not listed, because small helper windows come and go all the time.

`save` writes application names, process and window numbers, positions and sizes to one file in your private folder for temporary files. `compare` deletes it after it has shown the result. If macOS gives no window list or the result cannot be written, the file is kept and you can run `compare` again. A file that cannot be read, perhaps from another version, is kept until the next `save`. An empty lock file stays beside it. Both only read positions, and need no permission.

| Exit Status | `rescue`, `many` | `compare` |
| --- | --- | --- |
| `0` | Every check passed | No window moved |
| `1` | A check failed | A window moved |
| `2` | Something could not be checked | Nothing was saved, or it could not be read |

Leaving out `--fullscreen` does not change the exit status. Window titles are never read, printed or saved.

`CheckCore` compares and judges. It shares only the settings with `gather-windows`, so that a mistake in one is not repeated in the other. The tests give it stand-ins for `gather-windows` that are wrong on purpose, with invented windows.

## Test Applications

| Application | What It Does | Its Own Options |
| --- | --- | --- |
| Omnipark Test Windows | Opens a window anywhere, in any state | `--state normal\|minimized\|hidden\|fullscreen`, `--title TEXT`, `--count NUMBER` |
| Omnipark Test Frozen | Opens a window, then stops responding | `--freeze SECONDS`, 1 to 60, required |
| Omnipark Test Fighter | Moves its window back when something else moves it, and prints the count | None |
| Omnipark Test Reopener | Opens its window where it was when it last quit | None |

All four also accept:

- `--frame X,Y,WIDTH,HEIGHT`: whole points, measured from the top left corner of the main display. Positions to the left of it or above it are negative. The smallest size is 200 x 100. Test Reopener uses this only when it remembers no position.
- `--close-after SECONDS`: close earlier than the limit, which is 70 minutes (4200 seconds) by default.

Start the program inside the application, not with `open` or Finder. It closes itself when the program that started it ends, and refuses to start if it cannot tell which one that was.

```sh
".build/test-apps/Omnipark Test Windows.app/Contents/MacOS/omnipark-test-windows" --frame 200,200,400,300
".build/test-apps/Omnipark Test Frozen.app/Contents/MacOS/omnipark-test-frozen" --freeze 10
".build/test-apps/Omnipark Test Fighter.app/Contents/MacOS/omnipark-test-fighter"
".build/test-apps/Omnipark Test Reopener.app/Contents/MacOS/omnipark-test-reopener"
```

Each opens one window. Only Omnipark Test Windows can open several, 1 to 100 with `--count`, each a little further than the one before. It does so only with `--state normal`. When the windows are ready, the application prints a line for each one, with the place where it really is:

```text
opened pid=4242 window=981 frame=200,200,400,300 state=normal
```

A bad option is explained, opens no window and gives exit status `2`. Test Fighter prints `moved back` and the count each time it has moved its window back. If macOS put the window somewhere else, it says where in the line before. A return that macOS refused is named, but not counted. A script can stop reading the output at any time. Exit status `1` means that macOS did not put the window in the requested state.

It is always safe to close, quit or force-quit a test application. Only Test Reopener saves anything: its window position. To forget it:

```sh
defaults delete io.github.tgoeke.omnipark.test-reopener "NSWindow Frame OmniparkTestReopener"
```

## Live Check

`make live-check` opens small test windows for about a minute and checks the four applications. Ask the owner first, and do not move windows while it runs.

Do not start a test application yourself meanwhile: a position that Test Reopener saves during the check is lost. Do not close or hide windows either: the check reports a window that is no longer in view, and a minimized or hidden one that no longer exists. A second live check does not start while one is running. The position that Test Reopener remembers is put back at the end, and after Ctrl-C. Only if the check crashes or is killed with `kill -9` is it lost. The test applications close themselves in every case.

`make live-check LIVE_FLAGS=--fullscreen` also covers one display with a fullscreen window.

Moving the Test Fighter window from outside and reading the titles of test windows need Accessibility for the terminal. Without it, those checks are listed as not run. So is the check for saved window state on a Mac without a `~/Library/Saved Application State` folder. The script never asks for a permission. The test applications themselves need none.

Exit status: `0` all passed, `1` a check failed, `2` some checks could not run. Leaving out fullscreen does not count.
