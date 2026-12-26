# When `parktest restore` Cannot Return a Window

Start with the steps in [If a Window Is Missing After a Test](parktest.md#if-a-window-is-missing-after-a-test). This page is for what they leave open. If `parktest` is not installed, run `.build/release/parktest restore` in the main folder of this repository.

- [Before You Update or Remove](#before-you-update-or-remove)
- [If a Window Does Not Return](#if-a-window-does-not-return)
- [If No Window Moves at All](#if-no-window-moves-at-all)
- [If the Saved File Cannot Be Used](#if-the-saved-file-cannot-be-used)
- [What Restore Does](#what-restore-does)
- [Windows That Keep Moving Themselves](#windows-that-keep-moving-themselves)
- [The Saved Positions](#the-saved-positions)

## Before You Update or Remove

Do this while the version that you have is still installed. Another version cannot always use its saved places.

1. If a `parktest` is running, wait until it ends.
2. In Finder, choose **Go > Go to Folder** and look into each of these folders. It is fine if one does not exist.
   - `~/Library/Application Support/omnispacewm/ospark`
   - `~/Library/Application Support/omnipark`, which versions from before the renaming used
3. If neither has a file whose name begins with `parktest-positions`, nothing is saved. You can update or remove.
4. Otherwise, make a new folder of your own with a subfolder for each of the two places, because their files can have the same names. Copy the files of each place to its subfolder. Also copy `gather-windows` and `parktest` from `~/.local/bin` to the new folder, so that you keep the version that saved them.
5. Run the installed version:

   ```sh
   ~/.local/bin/parktest restore; echo $?
   ```

6. Update or remove only if the last line is `0` and all your windows are back. Otherwise stop, and use the rest of this page. A version from after the renaming does not look into the second folder: a file there needs the version that saved it.

If a window cannot be returned, put it back by hand. When all your windows are where you want them, you no longer need the saved places, and can update or remove.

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

- **The permission is missing, or OmniSpaceWM, OmniWM or another `parktest` is running.** The file is kept. Correct that, and run `parktest restore` again.
- **OmniSpaceWM or OmniWM is opened while `restore` runs.** It stops, and the file is kept. If some windows have moved by then, the exit status is `1`. Quit the application, and run `parktest restore` again.
- **The displays are not steady in time,** or macOS gives no window list or does not say when it started. The file is kept. Run `parktest restore` again.
- **The file cannot be used.** The output names it and the reason. See the next section.

## If the Saved File Cannot Be Used

`restore` never deletes such a file or changes what is in it, moves no window and gives exit status `2`. You can run it again at any time.

| What Is Wrong | What `restore` Does | What You Can Do |
| --- | --- | --- |
| It may not be opened or read, belongs to another account, is no ordinary file, or its folder is a link | Leaves it where it is | Correct what the output names, and run `restore` again |
| It is from another version of `parktest` | Leaves it where it is, and names both versions | Run `restore` with the version that wrote it, before the Mac restarts |
| It is damaged, or its windows do not fit its command | Sets it aside | Put the windows back by hand |
| The Mac has restarted since | Sets it aside, because no program can match the places to windows any more | Put the windows back by hand |

- **A file that stays where it is** holds up every test, which gives the same reason. If you cannot correct it, put your windows back by hand and move the file to another folder.
- **A file that is set aside** gets a new name, `parktest-positions-unusable-` with the date and time in UTC, and a number if that name is taken. It does not hold up a test. If it cannot be set aside, it stays where it is.
- **Later runs of `restore`** name every file that was set aside, also `parktest-positions-unusable.json` from an earlier version. As long as one of them is there whose windows were not returned, the exit status is never `0`, even if every window of the current file is back. One from before a restart is only named. If macOS does not list the folder, the exit status is never `0`.
- **A file that an earlier version set aside can still be usable.** Then the output says so. If there is no `parktest-positions.json` in the folder, give the file that name, and run `restore` again before the Mac restarts.
- **If the file is changed, replaced or moved away** while `restore` or a test runs, it is left as it is and not written again, and the exit status is not `0`. The next `restore` says what is wrong with it. **A limit remains:** `parktest` looks at the file right before it replaces, renames or deletes it, and cannot always notice what another program does in the instant between the two. So do not touch the file while `parktest` runs.
- **If a file that was set aside is moved or renamed** while `restore` looks at it, the output names it, and the exit status is not `0`. Run `restore` again.
- **If a window is out of reach,** [look first and then bring it back](gather-windows.md).

Put your windows where they should be. Then move the files that were set aside out of `~/Library/Application Support/omnispacewm/ospark`, or delete them. **Go > Go to Folder** in Finder opens the folder. No program deletes them.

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

Before a test creates its display, it saves the place of every window that it chose for the test in `~/Library/Application Support/omnispacewm/ospark/parktest-positions.json`. It saves no other window. If that fails, nothing moves. The file is deleted when every window is back or closed. While windows of `apps` are still in it, no other test starts. The windows of the other commands close with `parktest`, so what they saved is deleted when they are closed, unless the Mac has restarted since. While one may still be open, `restore` ends with `2` and keeps the file.

**A window stays in the file if:**

- it is minimized, on another Space or does not go back
- macOS does not give its place, unless it is closed
- its application never answered a request to return it
- a display changes, the Mac sleeps or macOS lists no displays right at the end. Then every window stays in it

**A window that was not hidden yet and is not in its place** stays in the file only if one of these is true. Any other, such as one that you moved yourself or whose display you unplugged, is left where it is.

- It is out of reach.
- A display changed while the parking display was added or removed, and the window is not wholly in view.
- A display changed at that time, and it was one that showed a part of the window.

**What the file holds:** the name, position and size of each physical display with the identifier that macOS gives it. For each window, the application, process number, start time of the process, window number, position and size. Also the command, the time, a code that macOS makes at each start, and a checksum of all this, which shows whether the file was changed. It never holds a title, and only your account can read it.

**A leftover copy:** if `parktest` is killed while it saves, a file named `parktest-positions.json.` with a long code and `.new` can stay in the same folder. No program uses or deletes it. When no `parktest` is running and your windows are back, you can delete it by hand.
