# Choose a Setup

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

When the permissions are done, OmniSpaceWM helps you choose how it should work, and then asks about your displays. You can change every choice later.

## The Welcome Window

After a short opening animation, **Welcome to OmniSpaceWM** appears. Its first page, **Check Your Mac**, shows the state of your permissions, separate Spaces and Stage Manager. Stage Manager is a macOS feature that groups windows at the side of the screen. For tiling, it should be off.

Before you choose, know that OmniSpaceWM's standard shortcuts use Option with the arrow keys. Many editors and terminals use those keys to move by word. You can [change a shortcut](change-a-shortcut.md) later, or [pause them all](pause-and-quit.md#pause-the-shortcuts).

Click **Continue**. **Mouse-first tiling** is already selected, so choose before you press Return:

- **To follow this guide,** choose **Scrolling columns** and make sure that **Replace built-in shortcuts** is on. It replaces built-in shortcuts that you changed.
- **To keep the settings and shortcuts you have now,** click **Skip Setup**.

| What would change | Mouse-first tiling | Keyboard-first tiling | Scrolling columns |
| --- | --- | --- | --- |
| How windows are arranged (default layout) | They split the display into smaller tiles (Dwindle) | The same (Dwindle) | In a row of columns that can go past the edge of the display (Niri) |
| Built-in workspaces still set to Niri | Follow the new default | Follow the new default | No change |
| Gap between windows | 24 instead of 16 | No change | No change |
| Centering the focused column | No change | No change | On when columns do not all fit |
| OmniSpaceWM's bar | Off. You keep the macOS menu bar | On | On |
| Focus follows the mouse | Off | No change | No change |
| Shortcuts | Only three keep a key: command palette, Menu Anywhere and Quake terminal. The other standard shortcuts are cleared | Reset to standard, except that focus moves to Option + H, J, K and L | Reset to standard |

- The shortcut row applies only while **Replace built-in shortcuts** is on. It starts on only if you have never changed a shortcut. It overwrites changes you made to built-in shortcuts.
- Under **Customise**, you can change the control style, the menu bar choice and animations before applying.
- Apply Setup does not change your displays or app rules.

Click **Apply Setup**. If it changed anything, the next page has an **Undo Setup** button while the window stays open.

The last page is a short tour. Click **Get Started** to close the window.

You can open this window again from **Help & Links > Welcome to OmniSpaceWM** in the status menu. It works the same way, except that the last button says **Done** instead of **Get Started**.

## Set Up Two or More Displays

With two or more displays connected, a second assistant, **Monitor Setup**, opens after Welcome closes. Follow [Set Up Two or More Displays](several-displays.md#set-up-two-or-more-displays), then come back here.

## What You Should See Now

- Open windows are arranged side by side, with small gaps.
- The focused window has a bright blue-green border.
- With OmniSpaceWM's bar on, a bar runs across the top of each display. It shows workspaces and app icons. By default, workspace 6 is a heart and workspace 7 is a rocket instead of a number.
- That bar hides the macOS menu bar on every display. Your previous choice returns when you turn off the bar or quit OmniSpaceWM normally.

If windows have not moved, open the status menu and look for a warning near the top.

---

**Next:** [Your First Ten Minutes](first-ten-minutes.md) · **Related:** [Use Several Displays](several-displays.md), [Workspace Bar](workspace-bar.md), [Change Settings](settings.md) · [All pages](README.md)
