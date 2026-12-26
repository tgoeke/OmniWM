# Testing

How to build and check the ospark tools. You need an Apple silicon Mac with macOS 27, and Xcode 27.3.

- [Build and Test](#build-and-test): no window opens or moves
- [What GitHub Checks](#what-github-checks): and what only your own Mac can check
- [Make the Package](#make-the-package): an installer for `gather-windows`
- [Build the Tools for Live Checks](#build-the-tools-for-live-checks)
- [Check a Rescue](#check-a-rescue): `gather-windows` with real test windows
- [Check Many Windows](#check-many-windows): both tools with up to 200 test windows
  - [Read the Results](#read-the-results)
  - [Stop the Check](#stop-the-check)
  - [Steps for the Runs with 50, 100 and 200 Windows](#steps-for-the-runs-with-50-100-and-200-windows)
  - [Steps for the Crash Test](#steps-for-the-crash-test)
- [Check Another Command](#check-another-command)
- [Exit Status](#exit-status)
- [Test Applications](#test-applications)
- [Live Check](#live-check)
- [How the Code Is Divided](#how-the-code-is-divided)

## Build and Test

```sh
make check
```

This builds everything, treats warnings as errors and runs every test that needs no window. No window opens or moves, and no display is created. The scripts start each program through `Scripts/without-windows.sh`, where macOS refuses it every contact with other programs, so even a broken option cannot move a window. It also means that `gather-windows` says there that it needs the permission. Whether it finds real windows is shown by [`ospark-check rescue`](#check-a-rescue).

## What GitHub Checks

After every push to the `ospark` branch, GitHub runs `make check` on a clean Mac with Xcode 27.3 and marks the commit: green if everything passed. A failure is red. A run that reaches the time limit is stopped and does not count as passed. In our trial, GitHub showed it as "cancelled". [`check.yml`](../.github/workflows/check.yml) says how, and has the time limit of 30 minutes at the top. If Xcode 27.3 is missing there or macOS is not version 27, the run fails.

GitHub's macOS can be older than yours, so a green mark says nothing about behavior that is new in a later version. The first step of each run prints its version.

A run can also fail after about 15 minutes with "The job was not acquired by Runner of type hosted". Then GitHub had no Mac free and tested nothing. Run it again.

| Check | GitHub | Your Own Mac |
| --- | --- | --- |
| The build, with warnings as errors | Yes | Yes |
| The tests and scripts of `make check` | Yes, except the tests that it lists | All of them |
| Installing, updating and removing the package | Yes | Never |
| `make check-signing`, which tries the signing with certificates made for the test | Yes, as `check-signing.sh full` | Yes, except signing the package itself |
| `make live-check`, `ospark-check rescue` and `ospark-check many`, which open and move real windows | Never | Yes, when you start them |

The last step, "List what did not run", names every skipped test with its reason, or says that the tests did not start. One test is always skipped on GitHub, only to show that the list works.

**To skip a test on GitHub,** first see it fail there for a reason that GitHub's Mac cannot change, such as a missing display. A slow or broken test is no such reason. Then add `GitHubRunner` to its target in `Package.swift`, import it, and mark the test:

```swift
@Test(.disabled(if: isGitHubRunner(), "It needs a real display"))
```

This is the only way that `make check` accepts, with the reason in one line of text. Besides it, only `arguments:` and `.timeLimit(.minutes(…))` may follow `@Test`. `Test.cancel`, `XCTSkip` and every other condition are refused, because the list could miss them, or a test could be skipped on your own Mac too. There the test still runs, even in a GitHub runner that you installed yourself.

## Make the Package

**Commit your changes first.** With uncommitted changes, also new files, it stops and names them, because `gather-windows --version` prints the commit. The package is built from a new copy of that commit, in `.build/package-source`.

```sh
make package
```

This builds an installer package with `gather-windows`, the license and the [instructions](../Installer/Instructions.txt), which also say how to remove it. It ends up in `.build/package`, and nothing is installed. The package is not signed, so macOS warns about a downloaded copy. Only a [release](releasing.md) is signed. It has no install script, and refuses Intel processors and macOS before version 27.

- **To remove a package that you built yourself,** replace the first command of the instructions, which accepts only a signed release. Compare the installed program with the one in the exact package that you installed, here version 0.1.0. Go on only if this prints nothing:

  ```sh
  folder="$(mktemp -d)"
  pkgutil --expand-full .build/package/gather-windows-0.1.0.pkg "$folder/package"
  cmp "$folder/package/gather-windows.pkg/Payload/usr/local/bin/gather-windows" /usr/local/bin/gather-windows
  ```

- **It asks before it replaces another program.** A small rule in [`distribution.xml`](../Installer/distribution.xml) looks whether `/usr/local/bin/gather-windows` exists without a receipt of our package in `/var/db/receipts`. It only looks whether files exist, and starts nothing. With `sudo installer`, the rule has administrator rights, like the whole command. The rule cannot see that something else replaced our program while the receipt is still there, and Installer does not let it follow a link to another disk. A copy that you put there by hand counts as another program. `make check` tries the rule with stand-ins for Installer. Only Installer itself can show the message.
- **To make a new version,** change the number in `VERSION`. It is written nowhere else.
- **Only packages that were built on GitHub are published,** because a local one names the account that built it.
- **The package goes to** `/usr/local/bin` and `/usr/local/share/doc/gather-windows`. It does not touch a copy in `~/.local/bin`.
- **For the people who get it,** [`INSTALL.md`](../INSTALL.md) is the full page, and [`Installer/release-notes.md`](../Installer/release-notes.md) the template for the notes of a release. Before a release, write there what is new. The rest is filled in when the [release is made](releasing.md).

`make check` compares the commands in `INSTALL.md` with the program. It also builds two versions from a copy of the folder, in `.build/package-check`, and looks into them without installing them. Only GitHub installs, updates and removes them, in a step of [`check.yml`](../.github/workflows/check.yml). No script in this repository installs anything or changes what macOS trusts.

`make check-signing` needs the package of `make check`. It uses a temporary keychain and no key of yours, and leaves your list of keychains alone. `make check` also tries the other scripts of a release, with stand-ins for GitHub and Apple.

## Build the Tools for Live Checks

`ospark-check` measures what `gather-windows`, `parktest` and other commands really do to the windows. It uses the `gather-windows` and `parktest` that were built beside it, not installed ones. So build everything first, in the main folder of this repository. The build replaces the `parktest` there. If you have used that one, first follow [Before You Update or Remove](parktest-restore.md#before-you-update-or-remove), with `.build/release/` in place of `~/.local/bin/`.

```sh
make apps
xcrun swift build -c release
```

`make apps` builds only the test applications, in `.build/test-apps`. The commands on this page run in the same folder.

## Check a Rescue

`ospark-check rescue` opens small test windows, loses some of them, runs `gather-windows` and prints one line for each criterion: passed, FAILED or not run, with the measurement. It should take about half a minute.

**Before you start:** [build the tools](#build-the-tools-for-live-checks) and ask the owner of the Mac. Do not move, open or close windows while it runs, because the check cannot tell who did it and would report a failure.

**It opens nothing** and gives exit status `2` if:

- OmniSpaceWM, OmniWM or a test application is running
- the terminal has no [permission](gather-windows.md#the-permission) to control other applications, or `gather-windows --dry-run` names one that it may not control
- one of your own windows is out of reach, because the rescue would move it. This is checked again before each rescue, both in the macOS window list and with `gather-windows --dry-run`
- one of your own windows is wholly outside every display, even if macOS does not list it as on screen. Closed and minimized windows, windows of hidden applications, windows of applications without a Dock icon, transparent windows and windows smaller than 100 by 50 points are left out. The check asks macOS whether a window is open, with a private function that only reads. It does not matter which Space the window is on. If you cannot find such a window, quit its application and open it again
- `gather-windows --dry-run` names an application that did not answer, or that has a window it cannot move. Wait for that application or quit it first

**Give the terminal full control for this check and for `many`.** If it may control only some applications, the check can notice that only partly: test applications that it may not control are not open yet at the start. Then test windows open, and the check can fail or end early.

If the first `--dry-run` reports a problem without naming an application, nothing opens and the exit status is `1`, because that is a fault in `gather-windows`.

```sh
.build/release/ospark-check rescue
```

**To stop,** press Ctrl-C. That closes the test windows and gives exit status `2`. If the command crashes or is killed, the test applications close themselves within two seconds.

Add `--fullscreen` to include a fullscreen test window. It covers a display for a few seconds and takes the keyboard focus.

**It ends early** if:

- an application stops answering or the displays change later. The exit status is `2`, or `1` if a check had already failed
- a `--dry-run` could not run or did anything wrong: a wrong answer about the test windows, a changed window, a printed title or too much time. No rescue runs after that
- one of your own windows was moved, resized, closed, hidden, shown or opened during a run. That includes a window that was minimized, in a hidden application or on another Space and is gone afterwards, if it is at least 100 by 50 points. Tabs, helper windows and closed windows that macOS still lists do not count, so before each run the check asks the applications which windows they have. If one with a Dock icon does not answer, the exit status is `2`

The counts of skipped windows are checked in every run while such test windows are open. If macOS does not leave a test window where a case needs it, for example wholly outside the displays, that criterion is reported as not run and the exit status is not `0`.

## Check Many Windows

`ospark-check many` tries `gather-windows` and `parktest` with up to 200 real test windows. **For a while it also hides your own windows,** all ordinary ones in view except those of the terminal application, for 20 seconds by default. [Prepare the Mac and follow the steps](#steps-for-the-runs-with-50-100-and-200-windows).

| Option | What It Does |
| --- | --- |
| `--windows NUMBER` | How many test windows to open, 4 to 200. Without it, 200 |
| `--keep-open` | Leaves the test windows open after the check until Ctrl-C, for the crash test |

What it does:

1. Four test applications open their windows, and the check spreads them over all displays. If macOS does not list every one, it closes the others and ends with `2`.
2. It moves the test windows past the edge of the display furthest to the right and runs `gather-windows`, up to five times if one run is not enough. Before each run, `gather-windows --dry-run` must name no window but the test windows, or nothing is moved. Afterwards, every test window must be within reach at its size, and none of yours may have moved, small ones included.
3. It spreads them again and runs `parktest apps --all --put-back`. **Your own windows disappear too**, except those of the terminal application, and return after 20 seconds.
4. It closes the test windows and compares your windows and the displays with the start, before the first run of `gather-windows`. Each display must have its position, resolution and refresh rate again.

It opens nothing and ends with `2` for the same reasons as `rescue`, and also if:

- `parktest` has saved positions, or macOS does not say whether it has. This is checked first, because a window may still be hidden
- macOS does not give the resolution of a display
- a window of the terminal application is not wholly on one display
- the test applications could close themselves too early with your settings

`parktest` can still refuse to start later, for example because an application does not answer. The check shows its reason.

### Read the Results

The check prints one line for each criterion, with the times, the windows that did not return, and the memory of the macOS window system. Criterion 4 is the [crash test](#steps-for-the-crash-test), and only appears with `--keep-open`. Criterion 7 is the order of the runs.

**How criteria 3 and 5 judge the windows that `parktest` hides:**

- **Which windows:** before `parktest` starts, the check finds out by itself which ones it must hide: the ordinary windows in view of every other application, but no dialogs or panels.
- **What must be true:** every one of them must be hidden completely, for the whole time, and return to within 1 point of its place and size. That includes ordinary ones that lie across two displays. The check looks at the macOS window list about ten times a second.
- **The only exception** is a window of yours that `parktest` returned several times and that moved itself away each time, as the Finder window that shows copy progress can do. It is no failure if `parktest` says so with the number of that window, and it is wholly in view where `parktest` says. Criteria 3 and 5 then name it, with its old and new place and "moved itself, and is in view".

**What else the results can say:**

- **If the check ends early,** the parts that were completed keep their results.
- **If `gather-windows` ended with `1` or something was wrong,** its output follows, and so do the lines of `parktest` that report anything unusual. A display that macOS moved and `parktest` put back is listed there. That is no failure if it is back at the end.
- **If macOS does not say how much memory it uses,** the line says "not measured", and the criterion counts as not run. So does criterion 3 if the check could not look often enough to measure the times.
- **If a window is not where it was,** the results give its application, window number and process, and its old and new place and size, for example `Notes, window 981 of process 4242: 100,100 800 x 600 to 103,100 800 x 600`. The first two numbers are the distance from the left and the top edge of the main display. The check never moves your windows itself. If `gather-windows` moved one, put it back by hand. If `parktest` did not return one, run the `restore` command at the end of the results.
- **Titles:** the check repeats only lines of the two tools that it knows, with names that come from macOS. Any other line could contain a title. It is counted but not shown, and criterion 8 is then not run. The [logs](parktest-logs.md) of both tools have the whole output.

### Stop the Check

Press Ctrl-C once. Hidden windows return first, which can take a minute or more with 200, and then the test windows close.

The check never ends `parktest` by force and never ends before it. If `parktest` takes longer than 10 minutes besides the time that windows stay hidden, the check asks it to stop in the same way. If `parktest` still runs five minutes after it was asked to stop, and every five minutes after that, the check says how many windows are still hidden, goes on waiting and keeps the test windows open. Another Ctrl-C gives the same answer at once, except when it comes before the check has noticed the first one.

If nothing changes any more, run `pkill -9 -x parktest` in another window of the same terminal application. Wait until the check has ended. Then run the command that the check printed. It works in any folder. If a window is still missing, see [If a Window Is Missing After a Test](parktest.md#if-a-window-is-missing-after-a-test).

### Steps for the Runs with 50, 100 and 200 Windows

About ten minutes in all. Do not use the Mac during a run. The screens may blink.

1. If a `parktest` is running, wait until it ends. Save your work, quit OmniSpaceWM or OmniWM, connect all displays, and leave fullscreen on each of them. Quit applications that often stop answering. Put every window of the terminal application wholly on one display: macOS can move one that lies across two or reaches past an edge, and `parktest` does not return it. The check refuses to start otherwise. Do the same with dialogs and floating panels of other applications, which `parktest` does not hide either. The check refuses to hide anything if one is not wholly on one display, and names it. Ordinary windows of other applications can stay as they are.
2. Before you build, follow [Before You Update or Remove](parktest-restore.md#before-you-update-or-remove), with `.build/release/` in place of `~/.local/bin/` if you ran `parktest` from there. Go on when `parktest-positions.json` is not there any more.
3. In the main folder of this repository, [build everything](#build-the-tools-for-live-checks).
4. Run `.build/release/ospark-check many --windows 50`. Small windows appear on every display, gather on the main display, spread out again and disappear with yours. After 20 seconds, all return, and the test windows close.
5. Go on only if every numbered line begins with `passed`, the count at the end is `0 failed, 0 not run`, and your windows are where they were. Other lines can follow. On the desk setup in [Tested Configurations](https://github.com/tgoeke/OmniSpaceWM/blob/docs/tested-configurations.md), expect one under `parktest said:` that the U32J59x moved by 1920 points and was put back. That is no failure. Otherwise stop here and keep the output.
6. Do the same with `--windows 100`, and check the same things.
7. Do the same with 200 windows, and leave them open for the crash test: `.build/release/ospark-check many --windows 200 --keep-open`. `gather-windows` may need more than one run. That is a result, not a failure. The results appear, and the test windows stay open.
8. Keep the output of every run. The results are saved nowhere else.

### Steps for the Crash Test

Go on only if the run with 200 windows passed. The test windows close themselves 70 minutes after they opened, so do this soon.

**If you need to stop early, or something goes wrong,** keep this order. The first window is the one where the check waits, and it opened the test windows. The second is the one where `parktest` runs.

1. If `parktest` still runs in the second window, press Ctrl-C there once. Wait until it has ended.
2. If a window is missing then, or `parktest` was killed, run `.build/release/parktest restore` once in the second window. Do it now, because the test windows can return only while they are open. Read the output, and check that the windows are back **before** step 3. If they are not, keep the output, record the test as failed, and do not run `restore` again.
3. Press Ctrl-C in the first window. The test windows close. If you press it too early, the check says that `parktest` still runs, and keeps the test windows open until it has ended.
4. If a window of yours is still out of reach, run `.build/release/gather-windows`.
5. Run `.build/release/parktest plan` to see the displays.

**The test:**

1. Open two more windows of **the same terminal application**, and go to the main folder of this repository in both. Put both wholly on one display, like every other window of the terminal application. Leave the first one alone. The windows of the terminal application stay in view.
2. In the second window, run `.build/release/parktest apps --all --hold 10 --put-back`. Wait until the first window says "All 200 test windows are hidden". If it does not within five minutes, stop as described above.
3. In the third window, run `pkill -9 -x parktest`. The parking display goes, and macOS puts the windows somewhere on the displays, many on top of each other. Wait until the first window says "The crash was seen", with a command for step 4 that works in any folder. If it does not within ten seconds, go on, and criterion 4 will not be run.
4. In the third window, run `.build/release/parktest restore; echo "Exit status $?"`. Expect every window back in its place and exit status `0`. Read the output, and check that the windows are back **before** you press Ctrl-C in the first window. If one is not back, or the status is not `0`, keep the output, record the test as failed, and do not run `restore` again. Go on with step 5 in any case.
5. In the first window, press Ctrl-C. The test windows close, and the results appear again. Criterion 4 is the check's own measurement of the crash test, from the last look before Ctrl-C: "200 of 200 test windows were in their places before Ctrl-C". Each window is compared with its place just before step 2. It fails if a window was not hidden before the crash or is not back, and names it, or if `parktest` still has saved positions. It is not run, and the exit status is `2`, if the check saw no crash, macOS did not say whether `parktest` has saved positions, macOS gave no window list at the last look, or the test windows closed too early. Criterion 5 also says whether your windows and the displays are as they were at the start.
6. If criterion 3 said that a window of yours moved itself, criterion 5 passes for it only if it is where it was just before step 2. If it is somewhere else but wholly in view, criterion 5 is not run, and names the window with both places, because the check does not see what `parktest restore` printed. Compare the new place with the line "moved its window … back by itself" from step 4, which must have the same window number. If they differ by more than 1 point, or step 4 printed no such line, count criterion 5 as failed and keep both outputs.

## Check Another Command

1. Run `.build/release/ospark-check save`.
2. Run the other command.
3. Run `.build/release/ospark-check compare`.

`compare` names each application with a window that has another position or size, or says that none moved. Windows that were opened, closed, hidden or shown in between are listed, but do not count as moved. Test applications are listed separately and do not change the exit status. Panels and small windows are included. Menu bars and transparent windows are not. A low window as wide as the display and at its top left corner counts as a menu bar while it is hidden. Windows smaller than 100 by 50 points that were opened, closed, hidden or shown are not listed, because small helper windows come and go all the time.

`save` writes application names, process and window numbers, positions and sizes to one file in your private folder for temporary files. `compare` deletes it after it has shown the result. If macOS gives no window list or the result cannot be written, the file is kept and you can run `compare` again. A file that cannot be read, perhaps from another version, is kept until the next `save`. An empty lock file stays beside it. Both only read positions, and need no permission.

## Exit Status

| Exit Status | `rescue`, `many` | `compare` |
| --- | --- | --- |
| `0` | Every check passed | No window moved |
| `1` | A check failed | A window moved |
| `2` | Something could not be checked | Nothing was saved, or it could not be read |

Leaving out `--fullscreen` does not change the exit status. Window titles are never read, printed or saved.

## Test Applications

| Application | What It Does | Its Own Options |
| --- | --- | --- |
| Ospark Test Windows | Opens a window anywhere, in any state | `--state normal\|minimized\|hidden\|fullscreen`, `--title TEXT`, `--count NUMBER` |
| Ospark Test Frozen | Opens a window, then stops responding | `--freeze SECONDS`, 1 to 60, required |
| Ospark Test Fighter | Moves its window back when something else moves it, and prints the count | None |
| Ospark Test Reopener | Opens its window where it was when it last quit | None |

All four also accept:

- `--frame X,Y,WIDTH,HEIGHT`: whole points, measured from the top left corner of the main display. Positions to the left of it or above it are negative. The smallest size is 200 x 100. Test Reopener uses this only when it remembers no position.
- `--close-after SECONDS`: close earlier than the limit, which is 70 minutes (4200 seconds) by default.

Start the program inside the application, not with `open` or Finder. It closes itself when the program that started it ends, and refuses to start if it cannot tell which one that was.

```sh
".build/test-apps/Ospark Test Windows.app/Contents/MacOS/ospark-test-windows" --frame 200,200,400,300
".build/test-apps/Ospark Test Frozen.app/Contents/MacOS/ospark-test-frozen" --freeze 10
".build/test-apps/Ospark Test Fighter.app/Contents/MacOS/ospark-test-fighter"
".build/test-apps/Ospark Test Reopener.app/Contents/MacOS/ospark-test-reopener"
```

Each opens one window. Only Ospark Test Windows can open several, 1 to 100 with `--count`, each a little further than the one before. It does so only with `--state normal`. When the windows are ready, the application prints a line for each one, with the place where it really is:

```text
opened pid=4242 window=981 frame=200,200,400,300 state=normal
```

A bad option is explained, opens no window and gives exit status `2`. Test Fighter prints `moved back` and the count each time it has moved its window back. If macOS put the window somewhere else, it says where in the line before. A return that macOS refused is named, but not counted. A script can stop reading the output at any time. Exit status `1` means that macOS did not put the window in the requested state.

It is always safe to close, quit or force-quit a test application. Only Test Reopener saves anything: its window position. To forget it:

```sh
defaults delete works.summitcode.omnispacewm.test-reopener "NSWindow Frame OsparkTestReopener"
```

## Live Check

`make live-check` opens small test windows for about a minute and checks the four applications. Ask the owner of the Mac first, and do not move windows while it runs.

Do not start a test application yourself meanwhile: a position that Test Reopener saves during the check is lost. Do not close or hide windows either: the check reports a window that is no longer in view, and a minimized or hidden one that no longer exists. A second live check does not start while one is running. The position that Test Reopener remembers is put back at the end, and after Ctrl-C. Only if the check crashes or is killed with `kill -9` is it lost. The test applications close themselves in every case.

`make live-check LIVE_FLAGS=--fullscreen` also covers one display with a fullscreen window.

Moving the Test Fighter window from outside and reading the titles of test windows need the [permission](gather-windows.md#the-permission) for the terminal to control other applications. Without any permission, those checks are listed as not run. If the terminal may control only some applications, they can fail instead, so give it full control. So is the check for saved window state on a Mac without a `~/Library/Saved Application State` folder. The script never asks for a permission. The test applications themselves need none.

The results at the end say what passed, failed or could not be checked. `make` itself ends with `2` for every failure. To get the exit status of the check, start it without `make`:

```sh
make apps live-check-build
.build/live-check .build/test-apps
```

Add `--fullscreen` at the end for the fullscreen window. The exit status is `0` if all passed, `1` if a check failed, and `2` if some checks could not run. Leaving out fullscreen does not count.

## How the Code Is Divided

| Part | What It Does |
| --- | --- |
| `OmniSpaceParkSettings` | Has the list of settings, reads and checks the file, and names the folders of the tools and the two window managers that they refuse to run beside |
| `OmniSpaceParkCore` | Makes the decisions, and holds the order of the steps and the report |
| `OmniSpaceParkMac` | Reads and changes the Mac. Only `SavedFolder` writes the saved positions, and only `LogFile` and `LogFolder` write and delete logs |
| `CVirtualDisplay` | The only code that touches the private display classes |
| `CheckCore` | Compares and judges. It shares only the settings with `gather-windows`, so that a mistake in one is not repeated in the other |
| `TestAppCore` | Has the rules of the test applications. `SavedPlace` in it looks for the saved positions, for both `parktest` and `ospark-check` |

- **Logs:** `RunLog` in `OmniSpaceParkCore` takes the events and writes them, and `KnownCases` finds the cases among them. It shares nothing with the code that moves windows. `LoggedParkingMac` and `LoggedMac` stand between that code and macOS, and pass every request on unchanged.
- **Tests** of `gather-windows` and `parktest` use a fake Mac, so they move no real window. It has its own clocks, and stands in for the test applications, sleep and crashes too. The tests of `CheckCore` give it stand-ins for `gather-windows` that are wrong on purpose, with invented windows.
- **Names:** ours follow OmniSpaceWM. Modules begin with `OmniSpacePark`, programs that you start with `ospark`, except `gather-windows` and `parktest`, and identifiers with `works.summitcode.omnispacewm`. "OmniWM" is only the original app. `Scripts/check-names.sh` refuses the names from before the first release, except in the one line of `docs/parktest-restore.md` that names the old folder.
- **The first versions** of `gather-windows` and `parktest` were deleted on December 24, 2026. Do not restore or copy them from the Git history.
