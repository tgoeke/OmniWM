# The Status Menu

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

The status menu is OmniSpaceWM's main menu. To open it, click the OmniSpaceWM button on OmniSpaceWM's bar. It is near the left end, after the Apple menu and the current app's menus. A right-click on the button opens the same menu. The app itself sometimes calls it the OmniSpaceWM menu.

OmniSpaceWM also has an icon in the macOS menu bar. A normal click on it opens the same menu. A right-click or Option-click shows the panel of hidden menu bar icons instead. The default bar covers this icon. See [Reach the macOS Menu Bar](workspace-bar.md#reach-the-macos-menu-bar).

## Warnings at the Top

These rows appear only when they apply.

| Row | Meaning |
| --- | --- |
| **Secure Input is on** | An app is protecting what you type, such as a password. Some shortcuts do not work until it stops. Click for details |
| **Resume Shortcuts** | You paused the shortcuts. Click to turn them back on |
| **Issues Detected** | OmniSpaceWM found a problem. Click to open Troubleshooting |
| **Enable "Displays have separate Spaces"** | The required macOS setting is off, so windows are not managed |

## Controls

Each tile turns one feature on or off. Rest the pointer on a tile to see an explanation.

| Tile | What it does | At first |
| --- | --- | --- |
| **Borders** | Outlines the focused window | On |
| **Workspace Bar** | Shows OmniSpaceWM's bar on each display | On |
| **Keep Awake** | Stops the displays from sleeping while you are away from the keyboard. Closing the laptop lid still puts the Mac to sleep | Off |
| **Focus Mouse** | Focuses a window when the pointer enters it | Off |
| **Focus Edge** | Lets focus continue to the next display at the last window | Off |
| **Mouse to Focused** | Moves the pointer to the window you focus from the keyboard | Off |
| **Follow Monitor** | Takes you along when you send a window to another workspace | Off |
| **Move Edge** | Lets a moved window continue to the next display, and follows it | Off |
| **Mouse Warp** | Moves the pointer across display edges using OmniSpaceWM's display map | On |
| **Hide Menu Icons** | Hides the menu bar icons you selected in Settings. Shown only when this Mac allows it | On, with no icons selected |
| **Dim Inactive** | Dims every window except the focused one | Off |

"At first" means the app's built-in default. Your settings may already differ.

## Menu Items

| Item | What it opens |
| --- | --- |
| **Show Hidden Icons** | The panel of hidden menu bar icons. Shown only when that feature is available |
| **Settings** | The Settings window |
| **App Rules** | Rules for how particular apps are handled |
| **Open Shell Folder** | The folder for bar styles and widgets |
| **Community** | Styles and widgets shared by other people. This is online content that you did not write |
| **Check for Updates...** | A check for a newer release of OmniSpaceWM. There are none yet. See [Update the App](update.md) |
| **Advanced** | Command-line access, and the settings file |
| **Diagnostics** | **Record a Problem**, **Measure Performance** and **Open Troubleshooting...** |
| **Help & Links** | The Welcome window, **About OmniSpaceWM** and web links |
| **OmniWM Sponsors** | The sponsors of OmniWM, the original project |
| **Quit OmniSpaceWM** | [Quits](pause-and-quit.md#quit), and brings hidden windows back |

- **Settings file:** **Advanced > Edit Settings File** opens the file in `~/.config/omnispacewm`. [Read this first](settings-file.md), or use the Settings window.
- **Recordings:** see [Record a Problem](record-a-problem.md) before you start or share one.

You can hide tiles and most items in **Settings > Menu Bar > Status Menu**. **Quit OmniSpaceWM** always stays.

---

**Related:** [Pause or Quit OmniSpaceWM](pause-and-quit.md), [Change Settings](settings.md), [Workspace Bar](workspace-bar.md) · [All pages](README.md)
