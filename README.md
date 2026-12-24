# omnipark

Two small programs for the parking display idea (WP10 and WP12 in `../omniwm-enhancements-spec.md`).

- **`gather-windows`** brings windows that you cannot reach back to the main display. It works without OmniWM.
- **`parktest`** tests whether windows can be hidden on a virtual display on this Mac. It is an experiment, not a daily tool.

Neither reads or records window titles, or opens or quits another application. Only `parktest` touches the display arrangement: it adds
its own display, and moves your physical displays back only if you ask it to (step 3).

## Walk-through

Set aside about 20 minutes. Save your work first. OmniWM must not be running. Do the steps in order, and stop if one goes wrong.

### 1. Build

Paste this into a terminal. The last line lets that terminal find the programs, so repeat it in any other terminal you use.

```sh
cd /Users/devopsterus/current/omni/omnipark
/usr/bin/swift build -c release
export PATH="/Users/devopsterus/current/omni/omnipark/.build/release:$PATH"
```

### 2. Look, without changing anything

```sh
parktest plan
gather-windows --dry-run
```

`plan` lists your displays and where the parking display would go: the bottom-right corner of the LG Ultra HD.
If either says that the Accessibility permission is missing, turn it on for the terminal it names, then quit and reopen that terminal.

### 3. Test with parktest's own windows

```sh
parktest own
```

You will see one test window on each display. Your screens may blink while the parking display is added.
The test windows disappear for about 20 seconds and come back. Then the results are printed.

**It may stop and say that macOS shifted your displays.** macOS can push the others aside to make room for a new display.
In that case parktest removes its display without moving any window. Check that the last lines say the displays are back, then decide
whether to allow it to correct the shift:

```sh
parktest own --put-back
```

`--put-back` moves your physical displays back to exactly where they were, in the same step that moves the parking display to its
corner. If you use it here, add it to the commands below too. Without it, parktest never sets a position for a physical display.

### 4. Test with three of your applications

Open the applications yourself, with one ordinary window each. Include one on the U32J59x. Don't choose the terminal you are using.

```sh
parktest apps --apps "Notes,Slack,Google Chrome"
```

One window of each disappears for about 20 seconds, then returns to the same place and size.

### 5. Sleep test

```sh
parktest apps --apps "Notes,Slack,Google Chrome" --hold 10
```

While it holds, choose Apple menu > Sleep. Wait 30 seconds, wake the Mac, sign in, and wait another 30 seconds.
Then press Ctrl-C. The windows come back, and the results say what happened.

### 6. Kill test

This shows where windows go if the program crashes. Start the same command as in step 5. In a second terminal, run:

```sh
pkill -9 -x parktest
```

Look where the windows went, then put them back:

```sh
parktest restore
parktest plan
```

`restore` records where it found each window. The last line of `plan` starts with
"Physical displays compared with just before the last test" and should end with "the same".

## If something goes wrong

| What you see | What to do |
| --- | --- |
| You want to stop | Press Ctrl-C once in parktest's terminal, and wait. Windows return first, then the display goes |
| A window is missing | `gather-windows` |
| parktest was killed or crashed | `parktest restore`, then `gather-windows` if a window is still missing |
| `gather-windows` mentions another Space | Switch to each Space and run it again. macOS hides windows on other Spaces from it |
| `gather-windows` names an application that is not responding | Wait, or force quit that application, then run it again |
| "macOS has not turned the new display on yet" | Open Control Center > Screen Mirroring and choose to use "OmniWM Parking" as a separate display |
| The parking display is still there | It goes away when parktest ends. Check with `parktest plan` |
| Your displays are in the wrong places | End parktest and run `parktest plan`. If they differ, fix them in System Settings > Displays |
| The screens go black or you are signed out | Sign in again. The parking display is gone. Do not repeat the test; report it |

Do not run `parktest own` or `apps` many times in a row. Creating 55 virtual displays in three minutes came before a macOS window
system crash on 27.0.1. parktest creates one per run and never retries.

## gather-windows

| Command | Behavior |
| --- | --- |
| `gather-windows` | Moves only windows that are out of reach: on the parking display, or with less than about 40 points showing beside the Dock and menu bar |
| `gather-windows --all` | Moves every ordinary window to the main display |
| `gather-windows --dry-run` | Lists what would move, by application. Works with `--all` |
| `gather-windows --force` | Runs even though OmniWM is running |

Exit status: 0 nothing is left out of reach, 1 some windows are (including any that `--dry-run` found), 2 it could not run.

It leaves minimized windows, hidden applications and fullscreen windows alone, and says how many.

If the macOS main display is virtual, such as a BetterDisplay virtual screen, windows go to the largest real display instead. macOS says
which displays are virtual through a private function. Without it, every display except "OmniWM Parking" counts as real. A window that
is already on another virtual display counts as within reach, because an iPad or AirPlay screen can be one too. `--all` moves it.

To have it available everywhere:

```sh
mkdir -p ~/.local/bin
cp /Users/devopsterus/current/omni/omnipark/.build/release/gather-windows ~/.local/bin/gather-windows
~/.local/bin/gather-windows --dry-run
```

## What parktest checks

- It records the position, size, mode and refresh rate of each physical display, and compares them after creating the display, after
  placing it, every second while watching, and at the end.
- While windows are parked, a difference must last 20 seconds before the test ends. Displays come back one at a time after sleep.
- Windows return only once the displays are awake and settled. If the time runs out while the Mac sleeps, parktest waits after the wake.
  If you end the test yourself, it waits for up to a minute.
- If a window's original place is no longer on a display, the window goes to the main display and its saved position is kept.
- The placement uses macOS's app-only scope, which macOS forgets when parktest ends.
- Closing the terminal, Ctrl-C and an ordinary `kill` all return the windows first. So does Log Out or Restart, but parktest cancels
  it: choose it again once the windows are back. `kill -9` cannot be caught, so the original positions are saved before anything moves.
- Exit status 0 means that every window was parked, stayed and came back, and the displays are as they were. Ending early gives 1.

## Files

| File | Contents |
| --- | --- |
| `~/Library/Logs/omnipark/parktest-*.log` | Results: application names, positions and sizes |
| `~/Library/Application Support/omnipark/saved-frames.json` | Original window positions. Deleted once every window is confirmed back or closed |
| `~/Library/Application Support/omnipark/displays-before.json` | Your physical displays before the last test |

Only you can read them. macOS may also keep a small color profile for "OmniWM Parking" in `/Library/ColorSync/Profiles/Displays`,
and its own record of the display.

## Remove

```sh
rm -f ~/.local/bin/gather-windows
rm -r ~/Library/Logs/omnipark ~/Library/Application\ Support/omnipark
```

## Develop

```sh
/usr/bin/swift test
```

The tests cover the decisions, not the live parts. They never create a display or move a window.

| Target | Contents |
| --- | --- |
| `OmniparkCore` | Geometry, rules, saved positions and reports, plus the code that reads displays and moves windows |
| `CVirtualDisplay` | The private `CGVirtualDisplay` classes, looked up by name when needed. Only `parktest` links it |

Checked against public sources on December 24, 2026: a 2x mode is given in points, with twice as many pixels allowed; the vendor
number must not be zero; macOS may shift other displays when one is added
([wuu 774](https://github.com/blueberrycongee/wuu/pull/774)); a new display can stay offline on 27.3
([Pinvou 914](https://github.com/Pinvou/pinvou-agent/pull/914)); and removal takes a moment, or waits for the program to end if the
display's configuration was changed ([go-macos/virtualdisplay](https://pkg.go.dev/github.com/go-macos/virtualdisplay)).
