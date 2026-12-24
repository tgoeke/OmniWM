# omnipark

Small tools for windows that are out of reach, and the test applications used to check them. So far only the test applications exist. The rescue command, the check command and the parking test are added by later stories.

Needs macOS 27 on Apple silicon and Xcode 27.3. Nothing is downloaded or installed. License: MIT.

The first versions of `gather-windows` and `parktest` were deleted on December 24, 2026, because they were written without approved stories. Do not restore or copy them from the Git history.

## Build and Test

```sh
make check
```

This builds everything, treats warnings as errors and runs every test that needs no window. No window opens. The applications are written to `.build/test-apps`. Use `make apps` to build only those.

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
