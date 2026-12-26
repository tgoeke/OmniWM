# The Tools at a Glance

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

These tools sit on top of window tiling. You can ignore all of them and still use OmniSpaceWM. Pick up one at a time.

| Tool | What it is for | Default shortcut | On by default |
| --- | --- | --- | --- |
| [Command palette](command-palette.md) | Find a window, a command, an app or a file | Control + Option + Space | Yes |
| [Clipboard history](clipboard-history.md) | Paste something you copied earlier | None. It is in the command palette | No |
| [Overview](overview.md) | See all workspaces and windows at once | Option + Shift + O | Yes |
| [Window switcher](window-switcher.md) | Switch between single windows, with pictures | Command + Tab and Option + Tab, once you turn it on | No |
| [Quake terminal](quake-terminal.md) | Type commands in a terminal over your windows | Option + Backtick | Yes |
| [Menu Anywhere](menu-anywhere.md) | Open an app's menus at the pointer | Control + Option + M | Yes |
| [Workspace bar](workspace-bar.md) | See and choose workspaces and apps | None, to show or hide it | Yes |
| [Widgets and panels](widgets.md) | Clock, volume, system stats and more on the bar | None, also for the System Stats panel | Yes |
| [Notifications](notifications.md) | List notifications kept by macOS | None | On the bar. Needs Full Disk Access |
| [Hidden Bar](hidden-bar.md) | Hide menu bar icons you rarely need | None, for its panel of icons | Yes, but it hides nothing until you choose apps |
| [Dim inactive windows](dim-inactive-windows.md) | Make the active window stand out | None | No |
| [App theming](app-theming.md) | Give a few other apps the colors of OmniSpaceWM | None | No |

These are the built-in shortcuts. The [setup you chose](choose-a-setup.md#the-welcome-window) can change or clear them.

To open Settings, click the OmniSpaceWM button on OmniSpaceWM's bar and choose **Settings**.

## Permissions for the Tools

Tiling needs only the [permissions from the first launch](first-launch.md#grant-the-permissions). Some tools can use more:

| Permission | What it adds | Without it |
| --- | --- | --- |
| Screen Recording | Window pictures in Overview, the window switcher and bar previews, and titles on tabs across the top | The tools work, but show no pictures |
| Full Disk Access | Hidden Bar, and the Notifications widget | Those two features do not work |
| Calendar, Location, Bluetooth, System Audio Recording | Parts of some bar widgets | Only that part is missing |

You grant permissions yourself in **System Settings > Privacy & Security**. After you turn on Full Disk Access, quit OmniSpaceWM and open it again. Screen Recording may need the same.

---

**Next:** [Command Palette](command-palette.md) · **Related:** [Keyboard Shortcuts](shortcuts.md), [The Status Menu](status-menu.md), [Change Settings](settings.md) · [All pages](README.md)
