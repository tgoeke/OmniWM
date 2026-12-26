# When `parktest restore` Cannot Return a Window

Start with the steps in [If a Window Is Missing After a Test](parktest.md#if-a-window-is-missing-after-a-test). This page is for what they leave open. If `parktest` is not installed, run it as `.build/release/parktest` in the main folder of this repository.

- [If a Window Does Not Return](#if-a-window-does-not-return)
- [If No Window Moves at All](#if-no-window-moves-at-all)
- [If the Saved File Was Set Aside](#if-the-saved-file-was-set-aside)
- [Before You Update or Remove](#before-you-update-or-remove)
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
- **The file was set aside,** or could not be set aside. See the next section.

## If the Saved File Was Set Aside

If `restore` cannot use the saved file, it renames it to `parktest-positions-unusable.json`, in the same folder, so that the next test can start. After that, `restore` finds nothing and ends with `0`, **although no window was returned.**

**The one rule: copy first, then try.** That file can be the only record of where your windows were, and the next file that is set aside replaces it. So copy it before you start another test, too.

1. **Copy the whole folder.** This makes a new folder in your home folder each time, and replaces nothing:

   ```sh
   cp -R ~/Library/Application\ Support/omnipark ~/omnipark-copy-$(date +%Y%m%d-%H%M%S)
   ```

   Go on only when it prints no error. "Permission denied" means that you may not read a file, because of its permissions or because it belongs to another account. Make the file yours, and copy again. This asks for an administrator's password and does not change what is in the file:

   ```sh
   sudo chown -h "$USER" ~/Library/Application\ Support/omnipark/parktest-positions*
   chmod -h 600 ~/Library/Application\ Support/omnipark/parktest-positions*
   ```

2. **Is there a `parktest-positions.json` in `~/Library/Application Support/omnipark`?** It is from a later test, or could not be set aside. Run `parktest restore` for it first. Go on when there is no file of that name any more. If the output tells you to delete the file, you can do that now, because you have the copy.
3. **Try the file that was set aside,** if its windows are still not in their places. Replace `COPY` with the name of the folder from step 1:

   ```sh
   cp -n ~/COPY/parktest-positions-unusable.json ~/Library/Application\ Support/omnipark/parktest-positions.json
   chmod 600 ~/Library/Application\ Support/omnipark/parktest-positions.json
   parktest restore
   ```

   To try the other file of the copy, if there is one, use its name, `parktest-positions.json`, in the first line.

**If it is set aside again,** the output says why:

- **"The Mac has restarted since the positions were saved":** no program can match the places to your windows any more. The copy still says, as text, where each window was.
- **"The saved positions are damaged or cannot be read":** if you updated `parktest` after the test, only the earlier version may be able to read the file. Do step 3 again with [that version](#use-an-earlier-version). Otherwise the file is damaged.

`gather-windows` then brings the ordinary windows that are out of reach back into view. Delete the copies only when every window is where you want it.

### Use an Earlier Version

In the `omnipark` folder that you cloned, list its earlier states with their times:

```sh
git reflog --date=iso
```

The first line that is older than the test is the version that you had then, if you built it at once. Each line begins with a code. If you have cloned the folder again since then, the list does not go back far enough. Then use `git log --date=iso`, and take the newest commit that is older than the test. Build that version in a folder of its own, with its code in place of `CODE`:

```sh
git worktree add --detach ../omnipark-earlier CODE
cd ../omnipark-earlier
xcrun swift build -c release
```

Stay in that folder, and run `.build/release/parktest restore` instead of `parktest restore` in step 3. Your installed version is not changed.

## Before You Update or Remove

Go on with the update or the removal when `parktest restore` ends with `0` **and** `~/Library/Application Support/omnipark` has no file whose name begins with `parktest-positions`.

- **It ends with `1` or `2`:** [If a Window Does Not Return](#if-a-window-does-not-return) and [If No Window Moves at All](#if-no-window-moves-at-all) say what to do. If only a display is not where it was, [correct that](parktest-behavior.md#if-macos-moves-a-display) and run `restore` again.
- **It never ends with `0`:** copy the folder as in [step 1](#if-the-saved-file-was-set-aside). Put the windows where you want them, with `gather-windows` for those that are out of reach. Then you can delete the files and go on.
- **There is a `parktest-positions-unusable.json`:** a file was set aside, perhaps long ago. Follow [If the Saved File Was Set Aside](#if-the-saved-file-was-set-aside). When you have the copy and your windows are in their places, you can delete the file and go on.
- **There is a `parktest-positions.json.new`:** `parktest` was killed while it saved. You do not need this file: `parktest` moves windows only after the saved file is complete. You can delete it.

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
