# Settings

Every wait and timeout of the ospark tools is a setting, and so are a few counts. Without a file, every tool uses the defaults. The times in the other documents are these defaults.

To change some, write only those in `~/.config/omnispacewm/ospark.json`. For example, to give a slow monitor 30 seconds after sleep:

```json
{ "parking.displayMissingAfterSleep": 30 }
```

Then check the result with `parktest settings`. It lists every setting with its value, default, accepted values and purpose, marks the changed ones and names the file. It changes nothing, and gives exit status `2` if the file has a mistake.

Times are in seconds, and decimals are accepted. Other programs can have files in that folder too: these tools read only `ospark.json`. No tool creates or changes the file, and nothing has to be built again. A run reads it once, at the start, and passes the settings on to the programs that it starts, so a change during a run counts from the next one.

Find your command:

- [Parking trials](#parking-parktest): `parking`
- [Lost-window rescue](#rescue-gather-windows): `rescue`
- [The check command](#check-ospark-check): `check`
- [Test applications](#testapps-test-applications): `testApps`

## Rules

- **The file must be** an ordinary file or a link to one, UTF-8 text and at most 100,000 bytes. A tool waits one second for it at most. If a link to its folder leads to nothing, for example to a disk that is not connected, that counts as a mistake.
- **If the file has a mistake,** the output names each one and what is accepted.
  - `ospark-check` and every `parktest` command except `restore`, `settings` and `log`, so also `plan`, stop at once. They open and move nothing, and exit with `2`.
  - `gather-windows`, `parktest restore` and the test applications continue with **all** of the defaults. `gather-windows` names the mistakes after the rescue.
- **`--hold`** wins over `parking.timeHidden`.
- **Results name the changes:** `parktest`, `ospark-check rescue` and `ospark-check many` end their results with each changed setting that they use, so that recorded results can be compared.

### Which Limits Must I Change Together?

Times that depend on each other are checked together. The output says which one to change next.

- **For a longer rescue,** change these five. `rescue.reading` must also end before `rescue.moving` does.

  | Setting | Limits |
  | --- | --- |
  | `rescue.moving` | The time until the last window is moved |
  | `rescue.whole` | The whole run |
  | `rescue.macOSDoesNotAnswer` | The time until the command gives up because macOS itself does not answer |
  | `check.rescueTime` | How long a rescue may take in `ospark-check` |
  | `check.timeFrozen` | How long the frozen test application does not answer |

- **For a longer wait after sleep,** `parking.displayMissingAfterSleep` and one look must fit into `parking.longestWaitAfterSleep`. Leave more room than that, because the time starts again each time a display changes.

## `parking`: `parktest`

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

## `rescue`: `gather-windows`

| Name | Default | Accepts | What It Is For |
| --- | --- | --- | --- |
| `rescue.request` | 1 s | 0.1 to 5 s | For an application to answer one request. ospark-check uses it too |
| `rescue.reading` | 4 s | 0.5 to 20 s | From the start until the windows of every application are read |
| `rescue.moving` | 7.5 s | 1 to 24 s | From the start until the last window is moved |
| `rescue.whole` | 8 s | 1.5 to 25 s | From the start until the end |
| `rescue.pauseBeforeLastLook` | 0.4 s | 0.05 to 5 s | Before the last look at moved windows, because some go back a moment later |
| `rescue.lastWindowList` | 0.5 s | 0.1 to 5 s | The least time for a window list from macOS, even if the rest is used up |
| `rescue.macOSDoesNotAnswer` | 9.5 s | 2 to 27 s | From the start until the command gives up because macOS itself does not answer |
| `rescue.log` | 0.2 s | 0.01 to 1 s | The longest that writing the log may hold up a rescue in all, and once more at its end |

## `check`: `ospark-check`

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

## `testApps`: Test applications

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

A test fails if these tables differ from the list in `OmniSpaceParkSettings`, or if a fixed wait is added to the code.
