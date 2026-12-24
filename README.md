# omnipark

Small tools for windows that are out of reach, and the test applications used to check them. So far there are the rescue command, `gather-windows`, and the test applications. The check command and the parking test are added by later stories.

Needs macOS 27 on Apple silicon and Xcode 27.3. Nothing is downloaded or installed. License: MIT.

The first versions of `gather-windows` and `parktest` were deleted on December 24, 2026, because they were written without approved stories. Do not restore or copy them from the Git history.

## Build and Test

```sh
make check
```

This builds everything, treats warnings as errors and runs every test that needs no window. No window opens or moves. The applications are written to `.build/test-apps`. Use `make apps` to build only those.

## Rescue Command

`gather-windows` brings windows that are out of reach back to the main display. It works without OmniWM, runs once and saves nothing.

```sh
xcrun swift build -c release --product gather-windows
.build/release/gather-windows --dry-run
.build/release/gather-windows
```

| Option | What It Does |
| --- | --- |
| None | Moves the windows that are out of reach |
| `--all` | Moves every ordinary window that is not already wholly on the main display |
| `--dry-run` | Lists how many windows of each application would move, and moves nothing |
| `--force` | Runs even if OmniWM or OmniWM Dev is running |

A window is out of reach if no display shows a piece of it at least 100 by 100 points, not counting the area behind the menu bar and the Dock. If the window is narrower or shorter than that, its full width or height must show. Our own parking display does not count. Every other display does, including an iPad.

- **Size:** windows keep their size unless they are too large for the display. Each one is offset from the one before while there is room.
- **Order:** no window is raised, so a rescued window can be behind another one.
- **Skipped:** minimized windows, fullscreen windows and windows of hidden applications are counted and left alone. Dialogs and panels are never moved. If one is out of reach, the command names the application and ends with status `1`.
- **Other Spaces:** only the Spaces in view are checked. Switch to another Space and run the command again.
- **Frozen applications:** the command names them and rescues the rest. It takes about eight seconds at most.
- **Windows that an application does not report:** the command names the application. Quit it and open it again. A sheet is not reported either, but it follows its window. The command says when a window may be a sheet: bring the others back first.

The terminal needs the Accessibility permission. Without it, the command says which application to turn on in System Settings > Privacy & Security > Accessibility.

| Exit Status | Meaning |
| --- | --- |
| `0` | No window was found out of reach, or every one was moved |
| `1` | A window, dialog or panel is still out of reach, or a window did not move, `--dry-run` found one out of reach, or something could not be checked |
| `2` | The command could not run: a bad option, no permission, no visible display, or OmniWM is running |

The output has application names and counts only, never window titles.

`OmniparkCore` makes the decisions, `OmniparkMac` reads and moves windows, and `gather-windows` connects them. The tests use a fake Mac, so they move no real window.

## Test Applications

| Application | What It Does | Its Own Options |
| --- | --- | --- |
| Omnipark Test Windows | Opens a window anywhere, in any state | `--state normal\|minimized\|hidden\|fullscreen`, `--title TEXT` |
| Omnipark Test Frozen | Opens a window, then stops responding | `--freeze SECONDS`, 1 to 60, required |
| Omnipark Test Fighter | Moves its window back when something else moves it, and prints the count | None |
| Omnipark Test Reopener | Opens its window where it was when it last quit | None |

All four also accept:

- `--frame X,Y,WIDTH,HEIGHT`: whole points, measured from the top left corner of the main display. Positions to the left of it or above it are negative. The smallest size is 200 x 100. Test Reopener uses this only when it remembers no position.
- `--close-after SECONDS`: close earlier than the limit of 70 minutes (4200 seconds).

Start the program inside the application, not with `open` or Finder. It closes itself when the program that started it ends, and refuses to start if it cannot tell which one that was.

```sh
".build/test-apps/Omnipark Test Windows.app/Contents/MacOS/omnipark-test-windows" --frame 200,200,400,300
".build/test-apps/Omnipark Test Frozen.app/Contents/MacOS/omnipark-test-frozen" --freeze 10
".build/test-apps/Omnipark Test Fighter.app/Contents/MacOS/omnipark-test-fighter"
".build/test-apps/Omnipark Test Reopener.app/Contents/MacOS/omnipark-test-reopener"
```

Each opens one window. For more windows, start the application again. When the window is ready, the application prints where it really is:

```text
opened pid=4242 window=981 frame=200,200,400,300 state=normal
```

A bad option is explained, opens no window and gives exit status `2`. A script can stop reading the output at any time. Exit status `1` means that macOS did not put the window in the requested state.

It is always safe to close, quit or force-quit a test application. Only Test Reopener saves anything: its window position. To forget it:

```sh
defaults delete io.github.tgoeke.omnipark.test-reopener
```

## Live Check

`make live-check` opens small test windows for about a minute and checks the four applications. Ask the owner first, and do not move windows while it runs.

`make live-check LIVE_FLAGS=--fullscreen` also covers one display with a fullscreen window.

Moving the Test Fighter window from outside and reading the titles of test windows need Accessibility for the terminal. Without it, those checks are listed as not run. So is the check for saved window state on a Mac without a `~/Library/Saved Application State` folder. The script never asks for a permission. The test applications themselves need none.

Exit status: `0` all passed, `1` a check failed, `2` some checks could not run. Leaving out fullscreen does not count.
