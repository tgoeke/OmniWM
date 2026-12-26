# Bring Back the Windows of an App

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

OmniSpaceWM can return an app's windows to their old workspaces when you quit the app and open it again.

This is off by default. Turn on **Settings > Workspaces > Reopened Apps > Restore Windows of Reopened Apps**. In the settings file, it is `restoreReopenedAppWindows` in the `general` section.

## What Comes Back

- The workspace, even if an app rule names a different one.
- The column width in a scrolling (Niri) workspace. The exact position among the columns may differ.

If your displays have changed, the window still returns to its workspace, on whichever display has that workspace now.

## The Two-Minute Limit

**You must reopen the app within two minutes of quitting it.** After that, OmniSpaceWM treats its windows as new. If OmniSpaceWM or the Mac restarts during those two minutes, the windows can still be restored afterward.

No time limit by default, with a setting to add one, is [planned](planned.md).

## When a Window Does Not Come Back

- **You closed the window while the app kept running.** OmniSpaceWM restores only the windows that were open when the app quit, and those closed in the five seconds before that.
- **The app had several windows.** OmniSpaceWM tells them apart by title. If titles have changed or are the same, it may treat a window as new.
- **The app did not reopen the window.** The app decides which ones to open.

---

**Related:** [App Rules](app-rules.md), [Use Workspaces](workspaces.md) · [All pages](README.md)
