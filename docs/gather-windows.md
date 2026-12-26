# Rescue Command

`gather-windows` brings windows that are out of reach back to the main display. It works without OmniWM and runs once. It saves nothing but its [log](parktest.md#logs). To install it, see the [README](../README.md#install).

```sh
gather-windows --dry-run
gather-windows
```

| Option | What It Does |
| --- | --- |
| None | Moves the windows that are out of reach |
| `--all` | Moves every ordinary window that is not already wholly on the main display. If there is no room left, one window can completely cover another |
| `--dry-run` | Lists how many windows of each application would move, and moves nothing |
| `--force` | Runs even if OmniWM or OmniWM Dev is running |

| Exit Status | Meaning |
| --- | --- |
| `0` | No window was found out of reach, or every one was moved and is wholly in view |
| `1` | A window, dialog or panel is still out of reach, a window did not move or does not fit, `--dry-run` found one out of reach, the displays changed, or something could not be checked |
| `2` | The command could not run: a bad option, no Accessibility permission, no visible display, or OmniWM is running |

The output has application names and counts only, never window titles.

## What It Moves

**A window is out of reach** if no display shows a piece of it at least 100 by 100 points, not counting the area behind the menu bar and the Dock. If the window is narrower or shorter than that, its full width or height must show. The parking display of `parktest` does not count. Every other display does, including an iPad.

**It leaves these alone:**

- **Minimized windows, fullscreen windows and windows of hidden applications.** They are counted.
- **Dialogs and panels.** If one is out of reach, the command names the application and ends with `1`.
- **Windows on other Spaces.** Only the Spaces in view are checked. Switch to another Space and run the command again.

## Where Windows Go

- **Size:** windows keep their size unless they are too large for the display. A size may differ by 20 points, because a terminal, for example, rounds it to whole characters. If a window does not become wholly visible at its size, the command names its application and ends with `1`.
- **Place:** each window is offset from the ones before while there is room, so that a piece of every title bar stays in view. One that is as high as the display is moved only to the side, and one that is as wide only down.
- **Covered windows:** a rescued window can still end up completely over another one, for example if it fills the display or if you run the command twice. Drag the front one away.
- **Order:** no window is raised, so a rescued window can be behind another one.

## While It Runs

Do not touch a rescued window until the command ends, above all with a longer `rescue.pauseBeforeLastLook`. It takes about eight seconds at most.

- **Just before each move,** the command reads the window again. It leaves the window alone if it is in view again, minimized, fullscreen or in a hidden application. Whether an application is hidden is asked only once, before the first of its windows is moved.
- **If you move a window** while the command moves it, it stays where you put it. If you also resize it, the output says that it has the wrong size. If you only resize it and leave its top left corner in place, the command cannot tell that from an application that changed the size, and sets its own size again.
- **If a display is connected, disconnected or moved** and the command sees it, it moves and resizes no more windows, even if the display is back a moment later. The output then says to run the command again.
- **If a window goes back,** the command sees it in one more look after 0.4 seconds (`rescue.pauseBeforeLastLook`). If it has to correct a size then, it waits that time again and looks once more, and does not correct it a second time. If the time runs out first, it says that it could not finish. It cannot notice a window that its application moves back later than that.

## What It Can Miss

**Windows that get lost during the run.** At the end, the command checks every open window again, also one that you just opened or that was minimized or hidden at the start. If one is out of reach, it names the application, says to run it again and ends with `1`. Run the command again yourself for these, which it does not notice:

- a window of an application that was opened during the run
- a window that you show during the run, if only the menu bar or the Dock covers it
- with `--all`, a window that you show during the run and that is in reach but not wholly on the main display

**Frozen and slow applications.** The command names a frozen application and rescues the rest. An application that freezes during a move can still carry it out later, and the output says so. If a slow application has many windows, the time can run out before all are back or checked. Then run the command again, or raise `rescue.moving` and the [limits above it](settings.md#rules).

**Windows that an application does not report.** The command names the application. Quit it and open it again.

- A sheet is not reported either, but it follows its window. The command says when a window may be a sheet: bring the others back first.
- Windows are told apart by the number that macOS gives each one. If an application does not give the number in time, the command compares positions, and then a window at almost the same place as a lost one can hide it.
- macOS keeps a list of all windows, also of tabs, closed windows, helper windows and windows on other Spaces. The command names a window from it only if macOS says that it is open on a Space in view, which it asks with private functions that only read. Without them, or if macOS refuses to say it of a window that may be lost, the command says that it could not check, and ends with `1`.
- A lost window and an open one that an application keeps out of view on purpose cannot be told apart.
- If macOS called a lost window closed, the command would miss it.
- Transparent windows and those smaller than 40 by 20 points are ignored.
