# Parking Test

`parktest` tries a parking display: a display that exists only in software, where a hidden window leaves nothing in view. It hides windows there for 20 seconds, returns them and measures what happened. It is a trial, not a tool for daily use.

- **A window is missing?** Follow the steps right below.
- **Starting a test?** Read [Before You Start](#before-you-start), then [Commands](#commands) and [Results](#results).

More pages:

- [When `parktest restore` Cannot Return a Window](parktest-restore.md)
- [What Happens to Windows and Displays During a Test](parktest-behavior.md): also sleep, `--put-back`, `fights-back` and `reopens`
- [Read the Last Log and Identify a Known Case](parktest-logs.md)

## If a Window Is Missing After a Test

This is also for a test that crashed or was killed. Do not touch the windows meanwhile.

1. If the test still runs, press Ctrl-C once in its terminal, and wait until it ends. Its windows return first.
2. If a window is missing then, run `parktest restore` and read its output. If you have just run it, read that output instead. It returns the windows that `apps` hid to their places. If it names a file that it could not use, see [If the Saved File Cannot Be Used](parktest-restore.md#if-the-saved-file-cannot-be-used).
3. If a window is still out of reach, save your work and run `gather-windows --dry-run`, which moves nothing. The next command has no undo, and makes a window smaller that is too large for the display: `gather-windows`. Its output says which display the windows went to, normally the main one, and what it could not move, such as dialogs.
4. Run `parktest plan` to see the displays.

If the commands are not installed, go to the main folder of this repository, put `.build/release/` before the name and keep what follows it: `.build/release/parktest restore`, `.build/release/gather-windows --dry-run`.

After a crash, macOS should remove the parking display and undo its display changes. It did so when this was tested on December 25, 2026.

### Exit Status of Restore

| Exit Status | Meaning |
| --- | --- |
| `0` | Every window is back, or was left in view because it kept moving itself, and every display is where it was, or there was nothing to restore. A file from before a restart of the Mac can still be there, and is only named |
| `1` | A window is not back, a display [is not where it was](parktest-behavior.md#if-macos-moves-a-display), the file could not be deleted or was changed, replaced or moved meanwhile, OmniSpaceWM or OmniWM was opened meanwhile, macOS did not list its folder, or there is still a file that was [set aside earlier](parktest-restore.md#if-the-saved-file-cannot-be-used) whose windows were not returned |
| `2` | Nothing was moved: the file cannot be used, or `restore` could not run. This also applies if a file that was set aside earlier is still there |

If it is not `0`, see [When `parktest restore` Cannot Return a Window](parktest-restore.md). Read the output after a `0` too: it names every file from before a restart.

## Before You Start

1. Save your work, and quit OmniSpaceWM or OmniWM.
2. Put your windows wholly on one display each, above all those of the terminal application. When the parking display is added or removed, macOS can move **any** window that lies across two displays or reaches past an edge.
3. Do not touch the displays or the windows during a test. The screens may blink.
4. Pause between tests: creating many virtual displays in a short time came before a macOS crash on an earlier version.

**`parktest` returns only the windows that it chose for the test.** If macOS moves another one, `parktest` neither returns nor reports it, and `parktest restore` does not know it. You have to put it back by hand. That can happen to:

| Command | Windows That It Does Not Return or Report |
| --- | --- |
| `own`, `fights-back`, `reopens` | Every window of yours |
| `apps --apps` | All but the front window of each named application |
| `apps --all` | Those of the terminal application, and all that it [cannot hide](#commands), such as dialogs |

**To stop a test,** press Ctrl-C once. The hidden windows return, and then the parking display is removed.

## Commands

Install `parktest` as the [README](../README.md#install) says. Begin with these two:

```sh
parktest plan
parktest own
```

| Command | What It Does | Needs the [Permission](gather-windows.md#the-permission) |
| --- | --- | :---: |
| `plan` | Lists the physical displays and says where the parking display would go. It creates and changes nothing | No |
| `own` | Hides one test window of its own from each display | No |
| `apps --apps "NAME,NAME"` | Hides the front window of each named application | Yes |
| `apps --all` | Hides every ordinary window in view, except those of the terminal application that runs the command | Yes |
| `fights-back` | Hides a test window that moves itself back, up to 10 times in 10 seconds | Yes |
| `reopens` | Quits a test application while its window is hidden, and opens it again | Yes |
| `restore` | Returns the windows that `apps` left hidden, for example because it was killed | Yes |
| `settings` | Lists every [setting](settings.md). It changes nothing | No |
| `log` | Prints the [log](parktest-logs.md) of the last run of `parktest` or `gather-windows`. It changes nothing | No |

If the terminal may control only some applications, `parktest` says that the others did not answer.

| Option | For | What It Does |
| --- | --- | --- |
| `--hold MINUTES` | `own`, `apps` | Keeps the windows hidden for 1 to 60 minutes, a whole number, or until Ctrl-C. The time goes on while the Mac sleeps |
| `--put-back` | `own`, `apps`, `fights-back`, `reopens` | Returns a display that macOS moved. See [If macOS Moves a Display](parktest-behavior.md#if-macos-moves-a-display) |

**To hide the front window of each named application:**

```sh
parktest apps --apps "Notes,Finder"
```

For the names, use the name that macOS shows in the menu bar, or the bundle ID. Capital letters do not matter. Visual Studio Code is called `Code`, and Brave is called `Brave Browser`. If a name is not open or fits more than one application, or an application has no ordinary window in view, `parktest` lists every problem and starts nothing.

**`--all`** leaves minimized and fullscreen windows, dialogs, windows of hidden applications and windows on other Spaces where they are. The output counts, by application, the windows in view that it cannot hide, and those that show less than a usable piece on any display. If an application with a window in view does not answer, `parktest` names it and starts nothing.

**`fights-back` and `reopens`** do not work from the folder where you installed `parktest`, because the test applications they need are not installed. Build everything in the main folder of this repository. If you have used the `parktest` in `.build/release` before, first follow [Before You Update or Remove](parktest-restore.md#before-you-update-or-remove) with that one, because the build replaces it:

```sh
make apps
xcrun swift build -c release
```

Then run one of the two:

- `.build/release/parktest fights-back` measures a window that moves itself back.
- `.build/release/parktest reopens` measures where a reopened window appears.

Read the result before you start the other one. If a display moved, first follow [If macOS Moves a Display](parktest-behavior.md#if-macos-moves-a-display).

[Awkward Applications](parktest-behavior.md#awkward-applications) says what they do and measure.

**No test starts if:**

- OmniSpaceWM, OmniWM or another `parktest` is running
- the windows of an earlier `apps` have not been restored, or its saved file [cannot be used](parktest-restore.md#if-the-saved-file-cannot-be-used) and is still in its place
- the positions cannot be saved, or the settings file has a mistake
- `gather-windows` is not in the same folder
- macOS lacks a private function that is needed
- another display has the numbers of the parking display

## Results

For `own` and `apps`, the output answers three questions with measurements:

1. Did each window stay where it was put and keep its size, also on the way back?
2. Did it return to within 1 point of its place and size?
3. Did each display stay where it was?

| Exit Status | Meaning |
| --- | --- |
| `0` | The test finished, and all three answers are yes. For `fights-back` and `reopens`: the trial finished with a measurement, and every display stayed where it was |
| `1` | A window or display did not do what it should, even if it was put back, or a test application or the saved positions could not be cleaned up |
| `2` | Nothing was started, or the test ended early or measured nothing, and nothing else went wrong. For `fights-back`, that includes an unknown place of the window at the end |

For `parktest restore`, use [its own table](#exit-status-of-restore). There, `0` can also mean that there was nothing to restore.

- **Names:** the output has application and display names, never window titles.
- **A window whose display changed during the test** goes where its display is now, or to the main display if its own is gone.
- **If the display moves after the window is back,** for example when the parking display is removed, the window counts as returned if it is at its original position and its own display still shows all of it. The output then says that this can be another place on that display.
- **The name of the parking display** is the one under which macOS listed it. If macOS gave none to `parktest`, look for **OmniSpaceWM Parking** in System Settings > Displays during the test.
