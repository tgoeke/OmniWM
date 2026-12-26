# Something Is Wrong

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Find your symptom in the table and try the first remedy. If that is not enough, open the page it links to.

If you already use [`osrec`](osrec.md) and its [shortcut](app-groups.md), press **Control + Option + Shift + W** before you move windows that are in odd places.

## Troubleshooting by Symptom

| What you see | Likely causes | What to do |
| --- | --- | --- |
| **A window is missing** | It is on another workspace, scrolled out of view, minimized, or its app is hidden | Press Control + Option + Space and search in **Windows** mode, or press Option + Shift + O for Overview. See [Find a Missing Window](missing-window.md) |
| **A window is on the wrong display** | Its workspace moved because a display disconnected, or the window was opened on another workspace | Drag it back by its title bar. See [A Window or Workspace Is on the Wrong Display](display-problems.md#a-window-or-workspace-is-on-the-wrong-display) |
| **A shortcut does nothing** | Password protection (Secure Input), paused shortcuts, a missing permission, no key assigned in your setup, or another app using the same keys | Look at the top of the status menu first. See [A Shortcut Does Nothing](shortcut-problems.md) |
| **Nothing tiles and no shortcut works after an update** | macOS no longer accepts the old permission for the new build | Check the permissions. See [Permission Problems After an Update](permission-problems.md) |
| **A settings error appears** | A typo or unsupported value in `settings.luau` or `init.luau` | Fix the file and line that the notice names. See [When the File Has a Mistake](settings-file.md#when-the-file-has-a-mistake) |
| **One app will not tile** | The window is floating, an App Rule applies, or it is a dialog | Click the window, then run **Toggle Focused Window Floating** from the command palette. See [Windows Do Not Tile](tiling-problems.md) |
| **No app tiles** | Missing Accessibility permission, or a macOS display setting is off | Look for a warning in the status menu. See [Windows Do Not Tile](tiling-problems.md) |
| **Focus jumps to another window** | A focus setting is on, or an app came forward by itself | Check three settings. See [Focus or Pointer Jumps](focus-problems.md) |
| **Windows moved after a display was connected or removed** | Workspaces move to a connected display when theirs goes away | Wait for all displays to connect. See [After a Display Change](display-problems.md#after-a-display-change) |
| **A thin strip of a window shows at a screen edge** | This is how OmniSpaceWM hides windows today | It is normal. See [Thin Strips at the Screen Edge](display-problems.md#thin-strips-at-the-screen-edge) |
| **OmniSpaceWM will not start** | Another window manager is running, or a permission is missing | Read the message it shows. See [OmniSpaceWM Will Not Start](start-problems.md#omnispacewm-will-not-start) |
| **OmniSpaceWM crashed** | A fault in the app | Open it again. See [OmniSpaceWM Crashed or Stopped Responding](start-problems.md#omnispacewm-crashed-or-stopped-responding) |

## Ask OmniSpaceWM What Is Wrong

OmniSpaceWM checks itself and lists what it finds.

1. Open the [status menu](status-menu.md).
2. Look for **Issues Detected** with a number. If it is there, click it.
3. OmniSpaceWM opens **Settings > Troubleshooting**. The **Health** section lists each problem with a suggested fix. Some have a button, such as **Open Settings**, **Try Again** or **Reveal Config Folder**.

If there is nothing to report, **Health** says **No issues detected**, and the menu has no **Issues Detected** row.

**No menu?** Open OmniSpaceWM again from `~/Applications` while it is running. This opens Settings, where you can choose **Troubleshooting**. The bar is turned on with **Styles & Widgets > Bar > Enable Workspace Bar**, and the icon in the macOS menu bar with **Menu Bar > Show OmniSpaceWM in Menu Bar**.

---

**Next:** [Find a Missing Window](missing-window.md) · **Related:** [Record a Problem](record-a-problem.md), [Glossary](glossary.md) · [All pages](README.md)
