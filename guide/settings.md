# Change Settings

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

You can change OmniSpaceWM in four places. Start with the first. You may never need the others.

| Where | Use it for | Skill needed |
| --- | --- | --- |
| [The Settings window](#opening-settings) | Nearly everything | None |
| [`settings.luau`](settings-file.md) | The same settings as a text file, plus a few that have no control in the window | Careful typing |
| [`init.luau`](init-script.md) | Your own shortcuts, palette commands and app groups | A little scripting |
| [`osctl`](command-line.md) | Asking or telling OmniSpaceWM something from Terminal | Basic Terminal use |

**Luau** is a small scripting language. Both `.luau` files are plain text, so any text editor can open them.

Before your first big change, make a copy of your settings. See [Back Up and Restore](backup.md). OmniSpaceWM does not keep old versions of `settings.luau` or `init.luau` for you.

## Opening Settings

1. Click the OmniSpaceWM button on OmniSpaceWM's bar. The [status menu](status-menu.md) opens.
2. Choose **Settings**.

You see a list of sections on the left and the controls for the chosen section on the right. The **Search settings** box at the top of the list is the fastest way to find a control.

You can also press Control + Option + Space to open the command palette, press Command + 4 for Commands, and type "settings". The Open Settings action has no shortcut by default. You can give it one under **Keyboard Shortcuts**.

Most changes apply at once and are saved to `settings.luau`. **App Rules** is different: it has **Save** and **Revert** buttons.

## A Tour of Settings

The names below are the ones in the sidebar.

### App

| Section | What is there |
| --- | --- |
| General | **Start at Login**, **Tile Settings Window** and update checks |
| Appearance | Two tabs. **App & Motion** has animations, tab rails and system-wide window corners. **Window Borders** has the colored outline around the focused window, and **Dim Inactive Windows** |
| App Theming | Copies OmniSpaceWM's colors into Ghostty, kitty, Neovim or your own template files. Everything is off until you turn it on |

Two warnings:

- **System-wide Window Corners** changes a macOS preference. It affects standard windows in other apps too, and it is not stored in `settings.luau`.
- **Check for Updates Automatically** is on by default. It looks for releases of OmniSpaceWM only. There are none yet. See [Update the App](update.md).

### Desktop

| Section | What is there |
| --- | --- |
| Styles & Widgets | The look and contents of the workspace bar, the island and the drawers. See [Styles and Colors](styles-and-colors.md) |
| Menu Bar | **macOS Status Item** sets what the OmniSpaceWM icon shows. **Status Menu** sets what its panel contains. **Hidden Bar** hides other apps' menu bar icons |
| Network & Permissions | Which widgets and add-on programs may use the network or open links, and switches for the built-in Weather and Lyrics services |

### Windows

| Section | What is there |
| --- | --- |
| Workspaces | Your list of workspaces, the name, home display and layout of each, and **Restore Windows of Reopened Apps** |
| Layouts | **Spacing** for gaps, **Niri** for scrolling columns, **Dwindle** for split layouts |
| Displays | **Arrangement** for how displays relate to each other, **Behavior** for what happens at display edges |
| App Rules | Exceptions for particular apps or windows |
| Overview | The zoomed-out view of your workspaces |
| Window Switcher | The Command + Tab and Option + Tab previews |

### Input

| Section | What is there |
| --- | --- |
| Keyboard Shortcuts | Actions and their shortcuts. Shortcuts from [`init.luau`](init-script.md) are listed under **Script Shortcuts** |
| Mouse & Trackpad | **Trackpad** for gestures, **Mouse & Focus** for dragging windows and for focus that follows the pointer |

Make a copy of your settings before you use **Reset to Defaults** on the Keyboard Shortcuts page. It replaces your own shortcuts.

### Tools

| Section | What is there |
| --- | --- |
| Command Palette | Which kinds of result the palette searches |
| Launcher | Saved apps, commands and scripts that you can start from the palette |
| Quake Terminal | The terminal that appears over your windows |

### Support

| Section | What is there |
| --- | --- |
| Troubleshooting | Current problems, and tools to record a problem. A number beside the name means that something needs attention |
| Advanced | Buttons to show or edit the settings file, the shell folder, **External Claims**, **Enable IPC** and the command-line tool |

---

**Next:** [Edit the Settings File](settings-file.md) · **Related:** [The Status Menu](status-menu.md), [Back Up and Restore](backup.md) · [All pages](README.md)
