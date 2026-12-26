# Hidden Bar

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Hidden Bar hides menu bar icons you rarely need, and shows them in a small panel when you ask. The feature is on by default but hides nothing until you choose apps.

**What it needs:** macOS 27 or later, the workspace bar turned on, and Full Disk Access. That permission lets OmniSpaceWM read almost all files in your account. If you would rather not grant it, skip this feature.

## Set It Up

1. Open **Settings > Menu Bar > Hidden Bar**.
2. If you see a message about Full Disk Access, choose **Open Full Disk Access Settings**. Turn on OmniSpaceWM, then quit and reopen it.
3. Under **Apps to Hide**, turn on each app whose icon you want hidden.

## Use It

- **Show the hidden icons:** choose **Show Hidden Icons** in the status menu. If you can [reach the macOS menu bar](workspace-bar.md#reach-the-macos-menu-bar), you can also right-click or Option-click the OmniSpaceWM icon there. A right-click on the OmniSpaceWM button on OmniSpaceWM's bar does not do this. It opens the status menu.
- **Use an icon:** click it to open its menu. Right-click to pass a right-click to the app.
- **Close the panel:** press Escape or click elsewhere.

A revealed icon hides again after a few seconds. **Rehide Delay** sets how long, from 2 to 30 seconds. The default is 5.

If an app shows **Unavailable**, OmniSpaceWM could not read its menu. Set **Left Click** for that app to **Native Menu**, and the app's own menu opens instead.

## Turn It Off

Turn off **Enable Hidden Bar** in the same place, or click the **Hide Menu Icons** tile in the status menu. Your icons return. The tile appears only when Hidden Bar can work on this Mac.

Hidden Bar works by changing the macOS setting that allows an app in the menu bar. If an icon does not return after a crash, open OmniSpaceWM again and turn Hidden Bar off. You can also check the app in the menu bar section of System Settings.

---

**Next:** [Dim Inactive Windows](dim-inactive-windows.md) · **Related:** [Workspace Bar](workspace-bar.md), [The Status Menu](status-menu.md) · [All pages](README.md)
