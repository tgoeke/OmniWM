# Find a Missing Window

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## Find It While OmniSpaceWM Is Running

If OmniSpaceWM is closed, go to [Rescue Windows Without OmniSpaceWM](#rescue-windows-without-omnispacewm). If it is running, the window is usually on a workspace you are not looking at.

1. Press **Control + Option + Space**. A search box opens, the command palette. If you see tabs, choose **Windows**. Type part of the app's name, select the window and press **Return**. OmniSpaceWM takes you to it.
2. Or press **Option + Shift + O** for **Overview**, which shows your workspaces and their windows as cards. If your setup has no shortcut for it, run **Toggle Overview** from the palette, under **Commands**.
3. If the workspace uses the scrolling **Niri** layout, the window may be past the edge of the screen. Press **Option + Left Arrow** or **Option + Right Arrow** to move through the row. On a display set to vertical, use **Option + Up Arrow** and **Option + Down Arrow**.
4. Look in the Dock. If the window is minimized there, click it. If its app is hidden, click the app's icon.
5. If it is a floating window, go to its workspace first. Then open the command palette, choose **Commands** if you see tabs, and run **Rescue Off-Screen Floating Windows**. It brings strays back onto a display. It checks only the workspaces that are showing, and it does not affect tiled windows.
6. If you still cannot find it, save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit). As it quits, it tries for about two seconds to return the windows it was hiding.
7. If the window is still missing, leave OmniSpaceWM closed and use the [rescue command](#rescue-windows-without-omnispacewm). Otherwise, open OmniSpaceWM again.

## Rescue Windows Without OmniSpaceWM

`gather-windows` returns windows that you cannot reach to the main display, even after a crash. It is a separate tool, which you [install](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/README.md#install) from the `ospark` branch. Unlike the app, it has been [tried with real windows](../tested-configurations.md), on one Mac.

**Did the window disappear during or after a `parktest` run?** Do not start here. End the test and run `parktest restore` first, as [the parking test says](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/docs/parktest.md#if-a-window-is-missing-after-a-test).

1. Save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit) if it is running. Quit the official OmniWM too, if you use it.
2. If the window may be on another macOS desktop, open Mission Control and choose that desktop at the top.
3. In Terminal, look at what would move. This shows app names and numbers of windows, and moves nothing:

   ```sh
   ~/.local/bin/gather-windows --dry-run
   ```

   If it says that Terminal needs permission to control other applications, [give it](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/INSTALL.md#4-give-the-permission) and try again.
4. Move the windows, and leave them alone until it finishes. **There is no undo, and a window that is too large for the display gets smaller:**

   ```sh
   ~/.local/bin/gather-windows
   ```

5. Look on the display that the result names, usually the main one. A rescued window can cover another one, so drag the front window aside to look behind it.
6. If you have found your window, open OmniSpaceWM again, unless you are removing it.

**If `gather-windows` finds nothing and you still cannot see the window,** click the app in the Dock and choose **Window > Center** in its menu bar, if it has that command.

- **It leaves alone** minimized windows, fullscreen windows, hidden apps and windows on other Spaces. It reports dialogs and panels that are out of reach, but does not move them.
- **It shows** app names and counts, never window titles. It writes a log of each run that could move a window in `~/Library/Logs/omnispacewm/ospark/`, also without titles. The newest 50 logs of the window tools are kept.
- **With `--all`,** it brings every ordinary window to the main display. This changes your whole arrangement.
- **With `--force`,** it runs beside OmniSpaceWM, which can hide the windows again.

[Bring Lost Windows Back](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/docs/gather-windows.md) has every detail.

---

**Next:** [Problems with Displays](display-problems.md) · **Related:** [OmniSpaceWM Does Not Start, or Crashes](start-problems.md), [Overview](overview.md) · [All pages](README.md)
