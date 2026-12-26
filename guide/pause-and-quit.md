# Pause or Quit OmniSpaceWM

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

OmniSpaceWM has no menu item that stops tiling while the app keeps running. Choose the smallest step that solves your problem.

| You want to | Do this |
| --- | --- |
| Type a character or use an app shortcut that OmniSpaceWM takes | [Pause the shortcuts](#pause-the-shortcuts) |
| Place one window freely | [Make that window float](floating-windows.md) |
| Have ordinary macOS windows | [Quit OmniSpaceWM](#quit) |

## Pause the Shortcuts

This gives the keys back to your apps. Windows stay tiled, and new windows are still arranged.

1. Press Control + Option + Space. If you see tabs, choose **Commands**.
2. Type `pause`, select **Pause or Resume Shortcuts** and press Return.

The focused window's border turns amber, and a label at the bottom of each display says **Shortcuts paused**.

To resume, choose **Resume Shortcuts** in the [status menu](status-menu.md). Open it from OmniSpaceWM's bar, or from its icon in the macOS menu bar if the bar is off. The palette shortcut is paused too.

If you do this often, give **Pause or Resume Shortcuts** its own key in **Settings > Keyboard Shortcuts**. That key keeps working during a pause. On the same page, **Pause Timeout** can resume the shortcuts for you. It starts as **Until Resumed**.

## Quit

Save your work in the [Quake terminal](quake-terminal.md) first. Quitting closes its tabs, also when it is hidden.

Open the status menu and click **Quit OmniSpaceWM**. OmniSpaceWM saves its layout and brings the windows it had hidden back onto your displays. This can take about two seconds. If a step in this guide needs OmniSpaceWM closed, open Activity Monitor and search for `OmniSpaceWM`. The app has quit when it is not in the list.

What to expect:

- Windows do not return to where they were before you started OmniSpaceWM. They keep their tiled sizes, and windows from hidden workspaces appear on top of others. You can move them freely again.
- The macOS menu bar returns to your earlier choice.
- Your other apps and documents stay open.

To go back to tiling, open OmniSpaceWM again.

A crash or **Force Quit** skips this cleanup. Hidden windows can be left at the edge of a display, and the macOS menu bar can stay hidden. Opening OmniSpaceWM again and then quitting normally is the first thing to try. If windows are still out of reach, see [Find a Missing Window](missing-window.md).

OmniSpaceWM does not open when you log in unless you turn on **Settings > General > Start at Login**.

---

**Next:** [The Status Menu](status-menu.md) · **Related:** [A Shortcut Does Nothing](shortcut-problems.md), [Let a Window Float](floating-windows.md), [OmniSpaceWM Does Not Start, or Crashes](start-problems.md) · [All pages](README.md)
