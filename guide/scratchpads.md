# Keep Windows in a Scratchpad

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## What a Scratchpad Is

A scratchpad is a place for windows that you want to call up over any workspace and then put away again, such as a calculator or notes. There are ten, numbered 1 to 10. Each can hold several windows. Only one is on screen at a time.

## Set One Up

The scratchpad commands have no default shortcuts, so assign two first. For scratchpad 1:

1. Open **Settings > Keyboard Shortcuts** and search for "scratchpad 1". This also finds scratchpad 10, so check the number.
2. Give a shortcut to **Toggle Scratchpad 1**. This shows and hides it.
3. Give another to **Toggle Scratchpad 1 Assignment for Focused Window**. This puts a window in or takes it out.

## Use It

1. Focus a window and press your assignment shortcut. The window floats and disappears, unless that scratchpad is showing. It is not closed.
2. Press the toggle shortcut. The window appears over your current workspace.
3. Press the toggle shortcut again to hide it. If other windows cover it, the first press can bring it to the front instead.

To take a window out for good, show the scratchpad, focus the window and press the assignment shortcut again. The window goes back into the tiled layout.

A visible scratchpad follows you when you switch workspaces. To make it hide when you focus another window, turn on **Settings > Workspaces > Hide Scratchpad When I Focus Another Window**. It is off by default.

If the workspace bar is on, each scratchpad that has windows shows there. Click it to show or hide the scratchpad. Right-click it for **Unassign from Scratchpad**.

## Limits

- OmniSpaceWM forgets which windows are in a scratchpad when it quits. An [app rule](app-rules.md) can put them back at startup.
- The toggle shortcut skips windows of apps that you hid with Command + H, and windows in macOS fullscreen.

---

**Next:** [Keyboard Shortcuts](shortcuts.md) · **Related:** [Let a Window Float](floating-windows.md), [App Rules](app-rules.md), [Change a Shortcut](change-a-shortcut.md) · [All pages](README.md)
