# Tested Configurations

What OmniSpaceWM, a remix of OmniWM, and its tools have been tested on, for anyone who wants to use them. As of December 26, 2026.

**Nothing has been tested in a running OmniSpaceWM yet.** The results so far come from automated tests, simulations, and live runs of the tools that work without the app. Update the table after every live test, and say what failed as well as what passed.

**The app and the tools got their present names on December 26, 2026.** The live results below are from the days before, unless one gives a later date. The automated tests passed again under the new names, except for the two of the app that are named below. For the window tools, `gather-windows`, `parktest` and `ospark-check`, those were 760 tests.

## Mac

| Item | Value |
| --- | --- |
| Model | MacBook Pro 16-inch (2024), M4 Max, 128 GB |
| macOS | 27.3.1 (26C91) |
| Xcode | 27.3 |

## Displays

### Desk

| Display | Position | Logical Size | Scale |
| --- | --- | --- | --- |
| PA32QCV (macOS main) | Center, bottom | 3360 x 1890 | 2x |
| TYPE-C | Center, top | 3360 x 1890 | 2x |
| U32J59x | Left, portrait | 2160 x 3840 | 1x |
| LG Ultra HD | Right, portrait | 1692 x 3008 | 2x |

Logical sizes are in points. The lid is closed, so the built-in display is off.

### Travel

The built-in display is the main display, with an iPad below it and one or more portable displays, usually in portrait.

## Results

| What | Desk | Travel | How It Was Checked |
| --- | --- | --- | --- |
| The app, OmniSpaceWM, based on OmniWM 0.9.7, with display ranks 4 to 8 | Simulated displays only | Not tested | Full OmniWM test suite, run serially: 12,736 tests passed before the app was renamed. After it, 12,695 tests of the main suite ran, and two failed. These two, about focus after closing a popup, come from the original release, and often fail on this Mac with its four displays, also without our changes. `make verify` and `make luau-check` passed |
| `osrec`, the layout recorder | Simulated layout only | Not tested | 146 tests passed. The recorder runs, but has had no app to record |
| `init.luau` | Not tested | Not tested | 29 tests passed against a stand-in for the app |
| Test applications | Passed with real test windows, December 24 and 25, 2026, including a fullscreen one | Not tested | Automated tests, and live checks with all four displays connected |
| `gather-windows` | Passed, December 24 and 25, 2026: windows past an edge or on the parking display returned at their size, a frozen application did not hold it up, and a fullscreen window was left alone. 200 lost test windows came back in 1.7 seconds. `--all` gathered 11 real windows. They can cover a window that was already on the main display. Once, on December 26, 2026, a Brave window could not be seen, and `gather-windows` reported nothing lost, because macOS reported the window within reach. **Window > Center** in Brave's menu bar brought it back | Not tested | `ospark-check rescue --fullscreen`, then called `omnipark-check`, run by the owner, live runs with real windows, and automated tests |
| `parktest` | Passed, December 25, 2026, with real windows, videos, a fullscreen game, sleep and a forced crash, and with 219 windows at once, also after a forced crash. The Finder window that shows the progress of copying did not stay across two displays. See [Parking Display Results](#parking-display-results) | Not tested | Live runs with all four displays connected, and automated tests |

## Parking Display Results

Measured on the desk setup on December 25, 2026, with a parking display of 1920 x 3900 points and no window manager running.

| Question | Answer |
| --- | --- |
| Do hidden windows stay hidden? | Yes, with video, beside a fullscreen window or game, and through sleep |
| Do they return to their place and size? | Yes, up to 219 windows at once, hidden in 17.5 seconds and returned in 13.7, including from the 1x U32J59x |
| Where are they if the program is killed? | On the main display, within reach. `parktest restore` returned all of them, 14 in one test and 219 in another |
| Do the physical displays stay where they were? | Three do. macOS moves the U32J59x by 1,920 points whenever the parking display is added, and again after sleep. Software has to put it back |
| What if a window moves itself back? | It wins, within 0.2 seconds every time |
| Where does a hidden application open again after quitting? | In view on the main display, in one try |

- **Cost:** about 30 MB of memory with 11 hidden windows and about 140 MB with 219, and no measurable extra processor time with 11.
- **Windows not wholly on one display** were moved by macOS when the parking display was added or removed. `parktest` puts back those that it chose for the test, with a visible jump. It neither returns nor reports any other.
- **Sleep:** the LG Ultra HD, connected through the PA32QCV and a CalDigit Element Hub, loses its connection for about three seconds after most wakes, with or without a parking display. Once, in one of four sleeps with a parking display, it did not return until the Mac was shut down and started again. The cause is unknown. It did not happen in two sleeps without a parking display.

## Where Windows Park on the Desk Setup

Simulated with OmniWM's own code, not observed.

| Windows on | Park at |
| --- | --- |
| PA32QCV | Right edge of the LG Ultra HD |
| TYPE-C | Right edge of the LG Ultra HD; short windows near the top use TYPE-C's own right edge |
| U32J59x | Its own left edge |
| LG Ultra HD | Its own right edge |

The parking display goes at (5052, 1929), touching only the bottom-right corner of the LG Ultra HD.

## Displays to Use for Certain Tests

- `parktest`, question 2 (does each window return to its place and size?): include a window from the U32J59x, the only 1x display.
- Disconnecting a portrait display: use the LG Ultra HD.
- Disconnecting and reconnecting one display on a trip: use only the iPad.
