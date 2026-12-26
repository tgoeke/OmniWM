# What Happens to Windows and Displays During a Test

Details of [`parktest`](parktest.md). If a window is missing now, go to [If a Window Is Missing After a Test](parktest.md#if-a-window-is-missing-after-a-test).

- [The Displays](#the-displays)
- [Windows That macOS Moves](#windows-that-macos-moves)
- [Stopping](#stopping)
- [Processor Use](#processor-use)
- [Sleep](#sleep)
- [If macOS Moves a Display](#if-macos-moves-a-display): the option `--put-back`
- [Awkward Applications](#awkward-applications): `fights-back` and `reopens`

## The Displays

- **The parking display** is 1920 x 3900 points. macOS shortens a window that is higher than the display it is on, so the parking display is higher than any display it was tried with. A window keeps its width even if it is wider.
- **Its place** touches the physical displays at one corner only. If macOS puts it anywhere else, the test stops before it hides a window.
- **Physical displays** are all the others, including an iPad.
- **Two displays that macOS cannot tell apart,** because both have the same macOS identifier, are known to `parktest` only by their place. If one of them moves, it counts as disconnected, and as another display that was connected. `parktest` then never puts it back, and a window from it goes to the main display. If the second one is connected later, the first is still recognized as long as it stays in its place.
- **If macOS lists no displays,** no window is hidden and nothing is measured meanwhile. After five seconds, the test stops. If macOS lists none at the end either, no window counts as returned, and the places of the windows of `apps` stay saved.

## Windows That macOS Moves

macOS can move a window that lies across two physical displays, or reaches past the edge of one, wholly onto one display. It can do so when the parking display is added and when it goes.

**A window that `parktest` did not choose for the test** is neither returned nor reported, and `parktest restore` does not know it. [Before You Start](parktest.md#before-you-start) says which windows that can be.

**A window that `parktest` chose** is returned, which you can see for a moment:

- **Late moves:** macOS can move the window of a slow application seconds later. So if a window reaches past an edge, `parktest` watches for six more seconds after the parking display has gone (`parking.windowsMoveLate`), and again after sleep.
- **If a display changes, or you click or press a key,** while the parking display goes or during that watch, `parktest` returns no window from then on, because you may have moved it yourself. It still watches until the time is over. A window that was back and that you then move stays where you put it, also after sleep.
- **These stay saved for `parktest restore`:** a hidden window that moves after such a change, click or key press, and a window that reached past an edge and moved while the parking display was added.

## Stopping

Ctrl-C, an ordinary `kill`, a closed terminal window, an error, a changed display and an application that does not answer all end a test in the same way: the windows that it hid return, and then the parking display is removed.

- **If a window does not go back,** or macOS does not say where it is, `parktest` keeps trying for about 10 seconds before it removes the display. An application that does not answer can make that longer, and the windows of the others return after its first request. If only some windows of an application do not answer, its others are still asked, for up to 10 seconds more.
- **Ctrl-Z** is ignored.
- **Output that nobody reads,** such as a full pipe, does not keep the windows from returning. Only the result at the end waits for a reader, and Ctrl-C then ends the program.
- **After `kill -9` or a crash,** nothing can return the windows at that moment. See [If a Window Is Missing After a Test](parktest.md#if-a-window-is-missing-after-a-test).

## Processor Use

While windows are hidden, `parktest` looks at the displays and windows about 20 times a second. On the desk setup, that used about 2% of one processor core, measured without a parking display. For a long `--hold`, a larger `parking.pauseBetweenLooks` reduces it.

## Sleep

When the Mac wakes, displays can vanish and return for some seconds. `parktest` therefore judges and moves nothing until the displays have been unchanged for five seconds, or for 15 if one is missing or has moved, including the parking display. That holds even after Ctrl-C, which it carries out afterwards. Then it prints where each hidden window is. The Mac can also run for some minutes with its screens off, which does not count as waking.

| After Waking | What Happens |
| --- | --- |
| Everything is as before | The test goes on. Displays that were only missing for a moment are listed in the results, but do not change the exit status |
| macOS removed the parking display | The output says so, and where each window went. The windows return and the test ends. The display is not created again |
| A physical display is not as it was | The windows return and the test ends. A window goes to the main display if its own display is still missing, or if a part of its place was on a missing display. Its original place is then not saved any more |
| The displays are not steady after two minutes | The output says so. The windows return to the displays that are there, and the test ends |

`fights-back` and `reopens` measure times that sleep makes worthless, so they stop. So does any test if the Mac sleeps while the parking display is being added.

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

`fights-back` and `reopens` use two of the [test applications](testing.md#test-applications), Omnipark Test Fighter and Omnipark Test Reopener. Each trial opens one test window in the middle of the main display, and moves only that one. None of your applications is quit or opened. But macOS can move your own windows when the parking display is added or removed, and these trials save no positions for them. So first put them wholly on one display each, as [Before You Start](parktest.md#before-you-start) says. The steps for the parking display, `--put-back` and every refusal are the same as for `apps`. Nothing starts either if the test application was not built with `make apps`, or is already running.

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
