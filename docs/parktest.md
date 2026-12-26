# Parking Test

`parktest` tries a parking display: a display that exists only in software, where a hidden window leaves nothing in view. It hides windows there for 20 seconds, returns them and measures what happened. It is a trial, not a tool for daily use.

- [Before You Start](#before-you-start)
- [Commands](#commands)
- [What Happens in a Test](#what-happens-in-a-test)
- [Results](#results)
- [Sleep](#sleep)
- [After a Crash](#after-a-crash)
- [If macOS Moves a Display](#if-macos-moves-a-display)
- [Awkward Applications](#awkward-applications)
- [Logs](#logs)
- [Known Rare Cases](#known-rare-cases)

## Before You Start

1. Save your work and quit OmniWM.
2. Put every window of the terminal application wholly on one display. macOS can move one that reaches past an edge, and `parktest` neither returns nor reports it.
3. Do not touch the displays or the windows during a test. The screens may blink.
4. Pause between tests: creating many virtual displays in a short time came before a macOS crash on an earlier version.

**To stop a test,** press Ctrl-C once. The windows return, and then the parking display is removed.

## Commands

Install `parktest` as the [README](../README.md#install) says. `fights-back` and `reopens` do not work from there, because the test applications they need are not installed. Run `make apps` in the main folder of this repository, and then `.build/release/parktest` there.

```sh
parktest plan
parktest own
parktest apps --apps "Notes,Finder"
```

| Command | What It Does | Needs Accessibility |
| --- | --- | :---: |
| `plan` | Lists the physical displays and says where the parking display would go. It creates and changes nothing | No |
| `own` | Hides one test window of its own from each display | No |
| `apps --apps "NAME,NAME"` | Hides the front window of each named application | Yes |
| `apps --all` | Hides every ordinary window in view, except those of the terminal application that runs the command | Yes |
| `fights-back` | Hides a test window that moves itself back, up to 10 times in 10 seconds | Yes |
| `reopens` | Quits a test application while its window is hidden, and opens it again | Yes |
| `restore` | Returns the windows that a killed `apps` left hidden | Yes |
| `settings` | Lists every [setting](settings.md). It changes nothing | No |
| `log` | Prints the [log](#logs) of the last run of `parktest` or `gather-windows`. It changes nothing | No |

| Option | For | What It Does |
| --- | --- | --- |
| `--hold MINUTES` | `own`, `apps` | Keeps the windows hidden for 1 to 60 minutes, a whole number, or until Ctrl-C. The time goes on while the Mac sleeps |
| `--put-back` | `own`, `apps`, `fights-back`, `reopens` | Returns a display that macOS moved. See [If macOS Moves a Display](#if-macos-moves-a-display) |

**Names:** use the name that macOS shows in the menu bar, or the bundle ID. Capital letters do not matter. Visual Studio Code is called `Code`, and Brave is called `Brave Browser`. If a name is not open or fits more than one application, or an application has no ordinary window in view, `parktest` lists every problem and starts nothing.

**`--all`** leaves minimized and fullscreen windows, dialogs, windows of hidden applications and windows on other Spaces where they are. The output counts, by application, the windows in view that it cannot hide, and those that show less than a usable piece on any display. If an application with a window in view does not answer, `parktest` names it and starts nothing.

**Nothing starts if:**

- OmniWM or another `parktest` is running
- the windows of an earlier `apps` have not been restored
- the positions cannot be saved, or the settings file has a mistake
- `gather-windows` is not in the same folder
- macOS lacks a private function that is needed
- another display has the numbers of the parking display

## What Happens in a Test

### The Displays

- **The parking display** is 1920 x 3900 points. macOS shortens a window that is higher than the display it is on, so the parking display is higher than any display it was tried with. A window keeps its width even if it is wider.
- **Its place** touches the physical displays at one corner only. If macOS puts it anywhere else, the test stops before it hides a window.
- **Physical displays** are all the others, including an iPad.
- **Two displays that macOS cannot tell apart,** because both have the same macOS identifier, are known to `parktest` only by their place. If one of them moves, it counts as disconnected, and as another display that was connected. `parktest` then never puts it back, and a window from it goes to the main display. If the second one is connected later, the first is still recognized as long as it stays in its place.
- **If macOS lists no displays,** no window is hidden and nothing is measured meanwhile. After five seconds, the test stops. If macOS lists none at the end either, no window counts as returned, and the places of the windows of `apps` stay saved.

### Windows That macOS Moves

macOS can move a window that lies across two physical displays, or reaches past the edge of one, wholly onto one display. It can do so when the parking display is added and when it goes.

- **`parktest` returns such a window,** which you can see for a moment. macOS can move the window of a slow application seconds later, so if a window reaches past an edge, `parktest` watches for six more seconds (`parking.windowsMoveLate`), and again after sleep.
- **Once a display has changed, or you click or press a key,** it returns no window any more, because you may have moved it yourself. It still watches until the time is over. A window that was back and that you then move stays where you put it, also after sleep.
- **These stay saved for `parktest restore`:** a hidden window that moves then, and one that reached past an edge and moved while the parking display was added.

### Stopping

Ctrl-C, an ordinary `kill`, a closed terminal window, an error, a changed display and an application that does not answer all end a test in the same way: the windows return, and then the parking display is removed.

- **If a window does not go back,** or macOS does not say where it is, `parktest` keeps trying for about 10 seconds before it removes the display. An application that does not answer can make that longer, and the windows of the others return after its first request. If only some windows of an application do not answer, its others are still asked, for up to 10 seconds more.
- **Ctrl-Z** is ignored.
- **Output that nobody reads,** such as a full pipe, does not keep the windows from returning. Only the result at the end waits for a reader, and Ctrl-C then ends the program.
- **After `kill -9` or a crash,** nothing can return the windows at that moment. See [After a Crash](#after-a-crash).

### Processor Use

While windows are hidden, `parktest` looks at the displays and windows about 20 times a second. On the desk setup, that used about 2% of one processor core, measured without a parking display. For a long `--hold`, a larger `parking.pauseBetweenLooks` reduces it.

## Results

For `own` and `apps`, the output answers three questions with measurements:

1. Did each window stay where it was put and keep its size, also on the way back?
2. Did it return to within 1 point of its place and size?
3. Did each display stay where it was?

| Exit Status | Meaning |
| --- | --- |
| `0` | The test finished, and all three answers are yes. For `fights-back` and `reopens`: the trial finished with a measurement, and every display stayed where it was |
| `1` | A window or display did not do what it should, even if it was put back, or a test application could not be cleaned up |
| `2` | Nothing was started, or the test ended early or measured nothing, and nothing else went wrong. For `fights-back`, that includes an unknown place of the window at the end |

`restore` has [its own](#exit-status-of-restore).

- **Names:** the output has application and display names, never window titles.
- **A window whose display changed during the test** goes where its display is now, or to the main display if its own is gone.
- **If the display moves after the window is back,** for example when the parking display is removed, the window counts as returned if it is at its original position and its own display still shows all of it. The output then says that this can be another place on that display.
- **The name of the parking display** is the one under which macOS listed it. If macOS gave none to `parktest`, look for **OmniWM Parking** in System Settings > Displays during the test.

## Sleep

When the Mac wakes, displays can vanish and return for some seconds. `parktest` therefore judges and moves nothing until the displays have been unchanged for five seconds, or for 15 if one is missing or has moved, including the parking display. That holds even after Ctrl-C, which it carries out afterwards. Then it prints where each hidden window is. The Mac can also run for some minutes with its screens off, which does not count as waking.

| After Waking | What Happens |
| --- | --- |
| Everything is as before | The test goes on. Displays that were only missing for a moment are listed in the results, but do not change the exit status |
| macOS removed the parking display | The output says so, and where each window went. The windows return and the test ends. The display is not created again |
| A physical display is not as it was | The windows return and the test ends. A window goes to the main display if its own display is still missing, or if a part of its place was on a missing display. Its original place is then not saved any more |
| The displays are not steady after two minutes | The output says so. The windows return to the displays that are there, and the test ends |

`fights-back` and `reopens` measure times that sleep makes worthless, so they stop. So does any test if the Mac sleeps while the parking display is being added.

## After a Crash

macOS should remove the parking display and undo its display changes, and did so when this was tested on December 25, 2026. Then:

1. Run `parktest restore`.
2. If a window is still out of reach, run `gather-windows`.
3. Run `parktest plan` to see the displays.

### What Restore Does

1. **It waits** until the displays have been unchanged for five seconds, or for 15 if they are not as they were saved. If that takes more than two minutes, it moves nothing and keeps the file. If the Mac sleeps meanwhile, the two minutes start again.
2. **It says where it found each window,** and returns it to its place and size.
3. **It watches** windows that reach past an edge, because macOS can move them a little later. It does so until six seconds after its start (`parking.windowsMoveLate`), or after the parking display was last there. If you click or press a key meanwhile, it moves none of them any more, but keeps their places saved. A window that was back and that you then move is left there, and its place stays saved.

A window follows its display if that is somewhere else now. It goes to the main display if its own is not connected, or if its place would now show less of it or of its title bar than before. What the menu bar or the Dock covers does not count as shown. The output names each display that is not where it was before the test, but `restore` never moves or creates a display.

**A limit remains:** macOS does not say what the menu bar and the Dock covered earlier. So if you change their settings or the resolution of the display before the window is back, it can go to the main display, or keep a place where the menu bar covers its title bar. `gather-windows --all` brings it out, but also brings every other ordinary window to the main display.

### Exit Status of Restore

| Exit Status | Meaning |
| --- | --- |
| `0` | Every window is back, or was left in view because it kept moving itself, and every display is where it was, or there was nothing to restore |
| `1` | A window is not back, a display is not where it was, or the file could not be deleted |
| `2` | Nothing was moved: the file is useless, or `restore` could not run |

### If a Window Does Not Return

Only the same window is moved: its process must have the same number and the same start time, and must still list the window. In every case but the first two, its place stays saved, so you can run `parktest restore` again.

| Case | What to Do |
| --- | --- |
| The window no longer exists | Nothing. The output names the application, and the window is removed from the file |
| The window [keeps moving itself](#windows-that-keep-moving-themselves) | Nothing, if it is wholly on the displays. It is left there and removed from the file, and the exit status can still be `0` |
| The window is minimized, or its application is hidden, even if it is in its place | Show it first. If you hide it while it returns, `restore` stops correcting its place and size |
| macOS does not say where the window is | Run it again |
| The application does not list the window, even if it is in its place | It may be on another Space: switch to that Space first. Some applications also keep a window that you closed, and macOS does not tell the two apart. Then quit the application first |
| The application does not answer, or the window does not go back | Run it again. If nothing else helps, quit the application first: its windows are then removed from the file. One window that does not answer does not keep the others of its application from returning |

Quitting an application can interrupt its work, such as copying in Finder.

**No window moves at all if:**

- **the file is damaged or from another version of `parktest`, or the Mac has restarted since.** The file is renamed to `parktest-positions-unusable.json`, and the next test can start. You can delete it.
- **the permission is missing, or OmniWM or another `parktest` is running.** The file is kept.

### Windows That Keep Moving Themselves

Some windows move themselves, such as the one in which Finder shows the progress of copying. If a window was seen back in its place and then moved away without a request, five times (`parking.selfMoves`), `parktest` and `parktest restore` do not ask it to return any more.

- **If it is wholly on the physical displays at the end,** also across an edge between two, its place is removed from the file, so it does not hold up the next test. One line says where it was left: "Finder moved its window 4014 back by itself 5 times, so it was left there. It is in view at …". In `apps`, question 2 still says "no", with exit status `1`.
- **If a part of it is out of view,** its place stays saved.
- **Not counted:** a window that never arrives, only changes its size or does not answer, and a move that comes with a change of the displays or a click. If the displays change meanwhile, the counting starts again.

### The Saved Positions

Before a test creates its display, it saves the place of every window in `~/Library/Application Support/omnipark/parktest-positions.json`. If that fails, nothing moves. The file is deleted when every window is back or closed. While windows of `apps` are still in it, no other test starts. The windows of the other commands close with `parktest`, so what they saved is simply deleted.

**A window stays in the file if:**

- it is minimized, on another Space or does not go back
- macOS does not give its place, unless it is closed
- its application never answered a request to return it
- a display changes, the Mac sleeps or macOS lists no displays right at the end. Then every window stays in it

**A window that was not hidden yet and is not in its place** stays in the file only if one of these is true. Any other, such as one that you moved yourself or whose display you unplugged, is left where it is.

- It is out of reach.
- A display changed while the parking display was added or removed, and the window is not wholly in view.
- A display changed at that time, and it was one that showed a part of the window.

**What the file holds:** the name, position and size of each physical display with the identifier that macOS gives it. For each window, the application, process number, start time of the process, window number, position and size. Also the command, the time and a code that macOS makes at each start. It never holds a title, and only your account can read it.

## If macOS Moves a Display

`parktest` never saves a display setting, and never changes a resolution or refresh rate. Without `--put-back`, it never sets the position of a physical display. If one moves because of the parking display, the test stops before it hides a window and reports the move.

**If the output says that a display is not where it was,** correct it in System Settings > Displays before you run anything else. The output gives the original position. Once every display is where it was, you can run the test again with `--put-back`.

**`--put-back`** returns a display to exactly where it was if it moves while `parktest` adds, places or removes its own display. It puts nothing back:

- **after a failure.** If a put-back fails, or anything else stops the test while the parking display is added or placed, such as Ctrl-C, the parking display is removed and no display is put back any more.
- **after a change at any other time,** which may be yours, or after a new resolution, or a display that is connected or disconnected. The test then stops, and from that moment `parktest` sets no position of a physical display.
- **if a mouse button or a key was used** since it began to add or remove its display. macOS does not say who moved a display, so it may have been you. Do not touch the mouse or the keyboard in that time if you want the put-back. `parktest` asks macOS only when the last click or key press was, never which key.

**A limit remains:** a change without a click or a key press looks the same as one by macOS, for example a change by another program, or one that you made just before that moment and that macOS carries out late. `--put-back` can undo such a change, so do not rearrange displays during a test.

The comparison at the end is not final if the parking display is still there, if macOS did not describe every display, or after a put-back. The output then says to run `parktest plan`.

## Awkward Applications

`fights-back` and `reopens` use two of the [test applications](testing.md#test-applications), Omnipark Test Fighter and Omnipark Test Reopener. Each trial opens one test window in the middle of the main display. None of your windows is moved, and none of your applications is quit or opened. The steps for the parking display, `--put-back` and every refusal are the same as for `apps`. Nothing starts either if the test application was not built with `make apps`, or is already running.

**`fights-back`** moves the window to the parking display again each time it has moved back. It stops after ten moves or ten seconds, whichever comes first.

- **The output** gives the time of each move and return, how often each side moved the window, as measured by `parktest` and as counted by Test Fighter, and where the window ended.
- **A move did not arrive in time** if the window stayed where it was for one second and Test Fighter counted nothing. macOS or the application refused it, or carried it out later. No measurement can tell these apart, so the output says of every move after it that it can be an earlier one, arriving late.
- **A move is undone** if Test Fighter counted a return.
- **Times** are measured by looking about 50 times a second.

**`reopens`** hides the window, quits the application normally, so that it saves its position, and starts it again while the parking display is still there.

- **The output** says which display the window opened on, and whether a physical display showed any of it, from the moment when macOS first listed it until one second after the application reported it. If the window moved in that time, the output gives its first and its last place.
- **What it can miss:** looks are about 0.02 seconds apart, so a shorter flash can be missed. If macOS listed the window too late, the output says what was not measured.
- **The saved position** of Test Reopener is deleted before the trial starts and after it ends, and no other setting of it.

At the end, or after Ctrl-C or an error, the test application is closed first, and then the parking display is removed. If `parktest` itself is killed, the test application closes itself within two seconds. The saved position then stays until the next `reopens`, or until you [delete it](testing.md#test-applications).

These answers are measurements. A window that wins the fight, or opens in view, does not change the exit status.

## Logs

Each run of `parktest` and `gather-windows` that can move a window writes a text file in `~/Library/Logs/omnipark`. The log is always on, because a rare problem cannot be repeated to order. If something looked wrong, print the last one:

```sh
parktest log
```

The first line is the path of the file, and older logs are beside it. The last one is the one that was made last, even if the clock was set back meanwhile. The name of a file has the start time in UTC, the command and its process number. The times inside are local.

**After a `parktest` that was killed and then `parktest restore`,** the last log is that of `restore`. The log of the killed run is the newest one before it in the folder, with `-parktest-` in its name: open that file itself.

- **What is in it:** everything that the run printed, and its exit status. For each request to a window, it has the application, the number that macOS gives the window, the time, how long the application took, and the places before and after. It also has changes of the displays, sleep, and for `parktest` changes to another Space.
- **Known rare cases:** a line with `KNOWN CASE` and its number for each [case](#known-rare-cases) of `parktest` that happened. If the log cannot prove it, the line says "could have happened". The line `No known case was seen.` means that none was found.
- **What is never in it:** window titles, document names, which key you pressed and where you clicked. A click or a key press is only a time, to the second, and there is one line at most for each second. While an application takes long to answer a request, only the last click or key press of that time gets a line. The logs stay on this Mac, and only your account can read them.
- **No log:** `plan`, `settings`, `log` and `--dry-run` move nothing and leave none. Nor does a run that a bad option or, for `parktest`, a mistake in the settings file stops at once.

### When a Log Is Incomplete

- **After Ctrl-C** during `restore` or `gather-windows`, which ends them at once, the last line says that the run was interrupted. There is no result, and the saved positions stay as they were. If Ctrl-C comes when `restore` is already updating them, it comes too late: the run ends normally, with its result. The cases 1, 2 and 6 are only found at the end of a run, so such a log does not name them.
- **After `kill -9` or a crash,** the log ends without a result or such a line. The run hands each line to macOS without waiting before a request, and waits for the disk only after the answer. So the log has everything up to that moment, except perhaps the lines of the last instant. If the disk was slow or did not answer, more can be missing, also requests that did move a window. Only a second program could prevent that.
- **If a log cannot be written,** the run goes on as usual, and one line after the result says so. That is also so if you made the folder read-only. A slow disk holds up a run only for the time in `parking.log` or `rescue.log`, and never between the last check and a request to move a window. From then on, nothing waits for the disk.

### Keep or Remove Logs

50 logs are kept. Each new one deletes the oldest beyond that. Every log starts with `omnipark log 5e0c8a41:`. A file without that or with another name is never deleted, and `parktest log` does not print it. Other files in the folder are left alone.

To remove all logs:

```sh
rm -r ~/Library/Logs/omnipark
```

## Known Rare Cases

These were found in reviews and simulated, and have not been seen with real windows. No window is lost in any of them. The [log](#logs) of a run has a line `KNOWN CASE` for each case that happened or could have, also for those that the results do not show.

| # | What happens | How to recognize it |
| --- | --- | --- |
| 1 | Several windows of one application are stuck, and its healthy ones are not returned in time | The application is named under "Still saved", at least one of its windows has "The application did not answer", and the exit status is `1`. `parktest restore` returns the rest |
| 2 | An application moves its own window at about the time of a click or key press, so the window is left there | "It was back, and was then moved during a click or a key press", although you did not move it. Exit status `1` |
| 3 | You drag a window less than a second before the Mac sleeps, a display changes or you minimize the window, and it is moved back | **Not in the results**, which say "yes". The log says `KNOWN CASE 3`, with the place where you dragged it, and whether the window was then seen back in its place. It can miss a click or key press less than about 0.2 seconds before a sleep that macOS did not announce |
| 4 | A display is unplugged, or the Space changes, between two requests for one window, and the second is still sent | For a display: question 3 names it as "not listed by macOS" or changed, with exit status `1`. **A change of Space is not in the results.** The log says `KNOWN CASE 4` for both, but for a Space not with the windows of `parktest own`, which need no other application |
| 5 | A window came back too small and does not take its size at the first request | "On the way back, its size was …" or, from `restore`, "It did not go back, and is at …" with the smaller size. Exit status `1` |
| 6 | With very many windows, the watch for late moves reads each one several times a second | **Not in the results.** The log says `KNOWN CASE 6`, with the longest time in the whole run that one look at all windows took, if that was more than a tenth of `parking.windowsMoveLate` and more than `parking.pauseBetweenReturns`: 0.6 seconds by default |
