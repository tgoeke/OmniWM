# Bring Lost Windows Back with `gather-windows`

`gather-windows` brings windows that are out of reach back to the main display. If the main display is itself only for parking, they go to the largest visible one, and the output says so. The command works without OmniSpaceWM and runs once. It saves nothing but its [log](parktest-logs.md).

**Did the window disappear during or after a `parktest` run?** Then start with [`parktest restore`](parktest.md#if-a-window-is-missing-after-a-test).

Save your work. If the window is on another desktop (Space), switch to that one first. Then look at how many windows of each application would move. This moves nothing:

```sh
gather-windows --dry-run
```

Move the windows that are out of reach, and leave the windows alone until the command ends. There is no undo, and a window that is too large for the display gets smaller:

```sh
gather-windows
```

With the default [settings](settings.md#rescue-gather-windows), a rescue takes about eight seconds at most, and the command gives up after 9.5 seconds if macOS itself does not answer.

To install the command, see the [README](../README.md#install). If you have the installer package, [Install and Use `gather-windows`](../INSTALL.md) explains it from the download to the removal, and what each message means. To build and try only this one, without installing it, run in the main folder of this repository:

```sh
xcrun swift build -c release --product gather-windows
.build/release/gather-windows --dry-run
```

Run it without `--dry-run`, as `.build/release/gather-windows`, to move the windows.

| Option | What It Does |
| --- | --- |
| None | Moves the windows that are out of reach |
| `--all` | Moves every ordinary window that is not already wholly on the main display. If there is no room left, one window can completely cover another |
| `--dry-run` | Lists how many windows of each application would move, and moves nothing |
| `--force` | Runs even if OmniSpaceWM or OmniWM is running |
| `--version` | Prints the version and the source commit, and does nothing else. It also says if the program was built with uncommitted changes, or if the commit is unknown |

| Exit Status | Meaning |
| --- | --- |
| `0` | No window was found out of reach, or every one was moved and is wholly in view. Also after `--version` |
| `1`, with `--dry-run` | A window, dialog or panel is out of reach, the displays changed, or something could not be checked, such as an application that the terminal may not control |
| `1`, without it | A window, dialog or panel is still out of reach, a window did not move or does not fit, the displays changed, or something could not be checked, such as an application that the terminal may not control |
| `2` | The command could not run: a bad option, no [permission](#the-permission) at all, no visible display, or OmniSpaceWM or OmniWM is running. Or macOS itself did not answer in time (`rescue.macOSDoesNotAnswer`), and nothing was moved |

The output has application names and counts only, never window titles.

## The Permission

Your terminal needs permission to control other applications, in **System Settings > Privacy & Security > System & App Protection Override**. Before macOS 27.3, the list is called **Device Control and Data Access**. The permission belongs to the terminal, so other programs that you run in it can use it too. [How to give it and take it back](../INSTALL.md#4-give-the-permission).

If the terminal may control only some applications, the command rescues only their windows. It names each other one that has a Dock icon or a window in view, says that the terminal may not control it, and ends with `1`. If macOS is set to ask first, an application may not answer in time.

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

Do not touch a rescued window until the command ends, above all if you have made `rescue.pauseBeforeLastLook` longer, the pause before the last look.

- **Just before each move,** the command reads the window again. It leaves the window alone if it is in view again, minimized, fullscreen or in a hidden application. Whether an application is hidden is asked only once, before the first of its windows is moved.
- **If you move a window** while the command moves it, it stays where you put it. If you also resize it, the output says that it has the wrong size. If you only resize it and leave its top left corner in place, the command cannot tell that from an application that changed the size, and sets its own size again.
- **If a display is connected, disconnected or moved** and the command sees it, it moves and resizes no more windows, even if the display is back a moment later. The output then says to run the command again.
- **If a window goes back,** the command sees it in one more look after 0.4 seconds (`rescue.pauseBeforeLastLook`). If it has to correct a size then, it waits that time again and looks once more, and does not correct it a second time. If the time runs out first, it says that it could not finish. It cannot notice a window that its application moves back later than that.

## When to Run It Again

At the end, the command checks the open windows again, also one that you just opened or that was minimized or hidden at the start. If one is out of reach, it names the application, says to run it again and ends with `1`.

It does not notice the following windows. For those, run it again yourself, even without a message:

- a window of an application that was opened during the run
- a window that you show during the run, if only the menu bar or the Dock covers it
- with `--all`, a window that you show during the run and that is in reach but not wholly on the main display

## Frozen and Slow Applications

The command names a frozen application and rescues the rest. An application that freezes during a move can still carry it out later, and the output says so. If a slow application has many windows, the time can run out before all are back or checked. Then run the command again, or raise `rescue.moving` and the [limits that go with it](settings.md#which-limits-must-i-change-together).

## Windows That an Application Does Not Report

If the command names an application with such a window:

1. **If it says that the window may be a sheet,** bring the other windows back first. A sheet is a dialog attached to another window. The application does not report it either, but it follows its window.
2. **Otherwise, or if it does not come back with them,** quit the application and open it again.

### How the Command Finds Them

macOS keeps a list of all windows, also of tabs, closed windows, helper windows and windows on other Spaces. The command names a window from it only if macOS says that it is open on a Space in view, which it asks with private functions that only read. Without them, or if macOS refuses to say it of a window that may be lost, the command says that it could not check, and ends with `1`.

- **Which window is which** is told by the number that macOS gives each one. If an application does not give the number in time, the command compares positions, and then a window at almost the same place as a lost one can hide it.
- **A lost window and an open one that an application keeps out of view on purpose** cannot be told apart.
- **If macOS called a lost window closed,** the command would miss it.
- **Transparent windows and those smaller than 40 by 20 points** are ignored.
