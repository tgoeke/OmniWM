# Use Workspaces

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## What a Workspace Is

A workspace is a set of windows that you show and hide together. OmniSpaceWM starts with nine. They have nothing to do with the desktops in Mission Control. Keep [one macOS desktop per display](spaces-and-fullscreen.md#keep-one-macos-desktop-per-display), and use OmniSpaceWM workspaces instead.

Each workspace has a home display. When you switch to a workspace, it appears on its display, and that display's previous workspace is hidden. The other displays do not change. You can [choose the display](several-displays.md#give-every-display-a-workspace).

Hidden windows are not closed. Their apps keep running. You may see a [very thin line](hidden-windows.md) of them at the edge of a display.

## Switch Workspaces

| Do this | What happens |
| --- | --- |
| Option + 1 to 9 | The workspace with that number appears on its display and gets focus |
| Control + Option + Tab | The previous workspace on this display comes back. Press again to return |
| Click a workspace in the workspace bar | That workspace appears |

**Switch to Next Workspace** and **Switch to Previous Workspace** step through the workspaces of the current display. They have no default shortcut. By default they go around at the end. To stop them there, turn off **Settings > Workspaces > Wrap Around**.

## Go Back by Pressing the Same Key

In **Settings > Workspaces**, turn on **Go Back When Switching to the Current Workspace**. Then pressing the shortcut of the workspace you are already on takes you to the previous one. It is off by default.

## Send a Window to Another Workspace

1. Focus the window.
2. Press Option + Shift + the number of the workspace, 1 to 9. For example, press Option + Shift + 9.

The window disappears from view if that workspace is hidden. **You stay where you are.** In this example, press Option + 9 to go to the window.

If you want to go along with the window, turn on **Settings > Displays > Follow Window to Monitor**. Despite its name, it also applies to moves between workspaces on one display.

| Do this | What happens |
| --- | --- |
| Control + Option + Shift + Up or Down Arrow | Sends the window to the previous or next workspace on this display |
| Control + Option + Shift + Page Up or Page Down | Sends the whole column to the previous or next workspace (Niri) |

If there is no next workspace, moving a window down can create one with the next free number.

## Name a Workspace

Workspaces have a fixed number, called the ID, and an optional display name. Shortcuts use the number, so renaming does not change them. Two of the default workspaces, 6 and 7, already have a symbol as their name.

1. Open **Settings > Workspaces**.
2. Click the pencil next to the workspace.
3. Type a name in **Display Name (optional)**, then click **Save**.

You can also right-click the workspace in the workspace bar and choose **Rename**, or run **Rename Workspace** from the Command Palette. To remove a name, clear the field.

## Add or Delete a Workspace

In **Settings > Workspaces**, click the plus button in the **Workspace Configurations** header. OmniSpaceWM picks the lowest unused number. Workspaces 10 and above appear in **Settings > Keyboard Shortcuts** without a shortcut, ready for you to assign one.

To delete a workspace, click the trash button. OmniSpaceWM refuses while the workspace has windows in it, and it always keeps at least one workspace. **Deleting a workspace also removes it from any app rules that used it.** The question on screen tells you how many rules are affected.

## Slot Shortcuts

A slot is a position on the current display, not a workspace number. Slot 2 means the second workspace of the display you are on. The **Workspace Slot** commands have no default shortcuts. They are useful if you want the same keys to work on every display.

---

**Next:** [Use the Mouse](mouse.md) · **Related:** [Use Several Displays](several-displays.md), [Overview](overview.md), [Workspace Bar](workspace-bar.md) · [All pages](README.md)
