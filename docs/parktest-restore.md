# When `parktest restore` Cannot Return a Window

Start with the steps in [If a Window Is Missing After a Test](parktest.md#if-a-window-is-missing-after-a-test). This page is for what they leave open.

- [If a Window Does Not Return](#if-a-window-does-not-return)
- [If No Window Moves at All](#if-no-window-moves-at-all)
- [If the Saved File Was Set Aside](#if-the-saved-file-was-set-aside)
- [What Restore Does](#what-restore-does)
- [Windows That Keep Moving Themselves](#windows-that-keep-moving-themselves)
- [The Saved Positions](#the-saved-positions)

## If a Window Does Not Return

`restore` moves only the same window: its process must have the same number and the same start time, and must still list the window. While a place stays saved, you can run `parktest restore` again.

Some steps say to quit an application. That can interrupt its work, such as copying in Finder.

| Case | Is Its Place Still Saved? | What to Do |
| --- | --- | --- |
| The window no longer exists | No | Nothing. The output names the application |
| The window [keeps moving itself](#windows-that-keep-moving-themselves), and is wholly on the displays | No | Nothing. It is left there, and the exit status can still be `0` |
| The window keeps moving itself, and a part of it is out of view | Yes | Stop what makes it move, for example let Finder finish copying. Then run `restore` again. If the window closes meanwhile, `restore` removes it from the file |
| The window is minimized, or its application is hidden, even if it is in its place | Yes | Show it, and run `restore` again. If you hide it while it returns, `restore` stops correcting its place and size |
| macOS does not say where the window is | Yes | Run `restore` again |
| The application does not list the window, even if it is in its place | Yes | It may be on another Space: switch to that Space, and run `restore` again. Some applications also keep a window that you closed, and macOS does not tell the two apart. Then quit the application first |
| The application does not answer, or the window does not go back | Yes | Run `restore` again. If nothing else helps, quit the application first: its windows are then removed from the file. One window that does not answer does not keep the others of its application from returning |

## If No Window Moves at All

- **The permission is missing, or OmniWM or another `parktest` is running.** The file is kept. Correct that, and run `parktest restore` again.
- **The displays are not steady in time,** or macOS gives no window list or does not say when it started. The file is kept. Run `parktest restore` again.
- **The file was set aside.** See the next section.

## If the Saved File Was Set Aside

`restore` sets the file aside as `parktest-positions-unusable.json`, in `~/Library/Application Support/omnipark`, so that the next test can start. After that, `restore` finds nothing and ends with `0`, **although no window was returned.**

**Do not delete that file yet.** It can be the only record of where your windows were. The next file that is set aside replaces it, so first give it a name that `parktest` does not use:

```sh
mv -n ~/Library/Application\ Support/omnipark/parktest-positions-unusable.json ~/Library/Application\ Support/omnipark/parktest-positions-kept.json
```

`mv -n` replaces nothing and does not say so. If `parktest-positions-unusable.json` is still there afterwards, use another new name, here and below.

The output gave one of two reasons:

- **"The Mac has restarted since the positions were saved":** no program can match these places to your windows any more. The file still says, as text, where each window was. Delete it when you do not need that.
- **"The saved positions are damaged or cannot be read":** `restore` cannot tell these causes apart. In the first two, the places can be intact, and the file can be the only copy.
  - It could not be read, for example because of its permissions.
  - Another version of `parktest` wrote it. Only that version can use it.
  - It is damaged.

For the second reason, look at the folder:

```sh
ls -l ~/Library/Application\ Support/omnipark/
```

1. If there is a `parktest-positions.json` too, it belongs to a later test. Run `parktest restore` for that one until it ends with `0`, and then go on.
2. The line of the kept file should begin with `-rw-------` and name your account. If it begins with a `-` but the rest is different, correct the permissions. If it begins with another letter, it is not an ordinary file, and `parktest` cannot use it.

   ```sh
   chmod 600 ~/Library/Application\ Support/omnipark/parktest-positions-kept.json
   ```

3. If you updated `parktest` after the test, build and install the version that you had then.
4. Give the file its first name, and try again:

   ```sh
   mv -n ~/Library/Application\ Support/omnipark/parktest-positions-kept.json ~/Library/Application\ Support/omnipark/parktest-positions.json
   parktest restore
   ```

If the file is set aside again, and neither the permissions nor the version was the cause, it is probably damaged. `gather-windows` then brings the windows that are out of reach to the main display. Delete the file only when every window is where you want it.

**If `restore` says that the file could not be set aside,** it tells you to delete it. Do not do that before you have looked at it in the same way and kept a copy in another folder.

## What Restore Does

1. **It waits** until the displays have been unchanged for five seconds, or for 15 if they are not as they were saved. If that takes more than two minutes, it moves nothing and keeps the file. If the Mac sleeps meanwhile, the two minutes start again.
2. **It says where it found each window,** and returns it to its place and size.
3. **It watches** windows that reach past an edge, because macOS can move them a little later. It does so until six seconds after its start (`parking.windowsMoveLate`), or after the parking display was last there. If you click or press a key meanwhile, it moves none of them any more, but keeps their places saved. A window that was back and that you then move is left there, and its place stays saved.

A window follows its display if that is somewhere else now. It goes to the main display if its own is not connected, or if its place would now show less of it or of its title bar than before. What the menu bar or the Dock covers does not count as shown. The output names each display that is not where it was before the test, but `restore` never moves or creates a display.

**A limit remains:** macOS does not say what the menu bar and the Dock covered earlier. So if you change their settings or the resolution of the display before the window is back, it can go to the main display, or keep a place where the menu bar covers its title bar. `gather-windows --all` brings it out, but also brings every other ordinary window to the main display.

## Windows That Keep Moving Themselves

Some windows move themselves, such as the one in which Finder shows the progress of copying. If a window was seen back in its place and then moved away without a request, five times (`parking.selfMoves`), `parktest` and `parktest restore` do not ask it to return any more.

- **If it is wholly on the physical displays at the end,** also across an edge between two, its place is removed from the file, so it does not hold up the next test. One line says where it was left: "Finder moved its window 4014 back by itself 5 times, so it was left there. It is in view at …". In `apps`, question 2 still says "no", with exit status `1`.
- **If a part of it is out of view,** its place stays saved.
- **Not counted:** a window that never arrives, only changes its size or does not answer, and a move that comes with a change of the displays or a click. If the displays change meanwhile, the counting starts again.

## The Saved Positions

Before a test creates its display, it saves the place of every window that it chose for the test in `~/Library/Application Support/omnipark/parktest-positions.json`. It saves no other window. If that fails, nothing moves. The file is deleted when every window is back or closed. While windows of `apps` are still in it, no other test starts. The windows of the other commands close with `parktest`, so what they saved is simply deleted.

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
