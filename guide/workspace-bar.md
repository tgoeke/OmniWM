# Workspace Bar

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

The workspace bar is a strip on each display that shows your workspaces and the apps open in each. It is on by default.

## The Default Bar Replaces the macOS Menu Bar

With the default style, the bar runs along the full width of the top edge, over the macOS menu bar. While it does, OmniSpaceWM sets the macOS option **Automatically hide and show the menu bar** to always. That option applies to every display.

- Your previous choice returns when you turn the bar off, move it away from the menu bar, or quit OmniSpaceWM normally.
- If OmniSpaceWM crashes, the menu bar can stay hidden. Open OmniSpaceWM again and quit it normally.
- The bar's Apple button opens the Apple menu. The app name beside it opens the current app's menus.

### Reach the macOS Menu Bar

With the default settings, pointing at the top edge does not give you a usable macOS menu bar. OmniSpaceWM's bar stays on top and takes the clicks there. To reach the macOS menu bar and the icons on it, do one of these. The first two settings are in **Settings > Styles & Widgets > Bar**. See [Move or Change the Bar](#move-or-change-the-bar).

- **Keep the bar where it is:** set **Window Level** to **Normal** or **Floating**. When you point at the top edge, the macOS menu bar then appears over OmniSpaceWM's bar and takes the clicks.
- **Have your normal menu bar back:** set **Position** to **Below Menu Bar** or **Bottom**.
- **Hide the bar on one display for now:** run **Toggle Workspace Bar** from the command palette, then point at the top edge if the macOS menu bar is still hidden. Run it again to bring the bar back.

## What Is on It

The default style shows these, from left to right:

| Area | Items |
| --- | --- |
| Left | Apple menu, app menu, OmniSpaceWM button, workspaces, scratchpads |
| Center | Title of the focused window |
| Right | Now playing, notifications, volume, Wi-Fi, battery, Control Center, system stats, clock |

Items with nothing to show stay hidden. For example, you see no scratchpad pills until you use a scratchpad.

## Use It

| Action | Result |
| --- | --- |
| Click a workspace | Go to that workspace |
| Click an app icon | Go to that window |
| Rest the pointer on an app icon | See a preview of the window |
| Right-click a workspace | Menu with **Focus Workspace**, **Move Focused Window Here**, **Move All Windows to Workspace**, **Rename…** and layout choices |
| Click or right-click the OmniSpaceWM button | Open the status menu |
| Turn the mouse wheel over the OmniSpaceWM button or the workspaces | Next or previous workspace on that display |
| Click an item on the right | Open its panel |

## Turn It On or Off

- **Everywhere:** open the status menu and click the **Workspace Bar** tile. Or use **Enable Workspace Bar** in **Settings > Styles & Widgets > Bar**.
- **One display, for now:** run **Toggle Workspace Bar** from the command palette. It hides the bar on the display you are using. Run it again to bring it back. You can assign it a shortcut.

Turning the bar off also turns off Hidden Bar.

## Move or Change the Bar

Open **Settings > Styles & Widgets > Bar**. Choose **All Displays**, or pick one display to give it its own settings.

| Setting | What it does | Default style |
| --- | --- | --- |
| **Position** | Over the menu bar, below it, bottom, left or right | Overlapping Menu Bar |
| **Full Width** | Spans the whole edge | On |
| **Window Level** | How high the bar sits above other windows: **Normal**, **Floating**, **Status Bar**, **Popup** or **Screen Saver**. With the bar over the menu bar, **Normal** and **Floating** let the macOS menu bar take clicks while it shows. The others keep OmniSpaceWM's bar on top | Popup |
| **Reserve Space for Workspace Bar** | Keeps tiled windows clear of the bar | On |
| **Notch Mode** | What to do around a MacBook notch | Right of Notch |
| **Show Workspace Labels** | Shows workspace names | On |
| **Deduplicate App Icons** | One icon per app, with a count | Off |
| **Hide Empty Workspaces** | Hides unused workspaces here and in Overview | Off |
| **Automatically hide and show the workspace bar** | Shows the bar only when the pointer touches its edge | Off |
| **Hide in Native Fullscreen** | Hides the bar on a display showing a macOS fullscreen window | Off |
| **Window Hover Previews** | Previews when you rest on an icon | On |
| **Notification Badges** | Shows Dock badges on app icons, as a dot or as text | Off |

**Reset Bar Settings to Style Defaults…** resets all bar settings of the style that is selected in the editor, also older changes. That can be a style that you only preview, so check its name first. The button keeps the settings of single displays, the widget layout, effects and the **All styles** settings. For one display, pick it and click the reset button beside a setting, which then follows the style again. No reset brings back an earlier value of your own: enter that again.

**Permission:** none for the bar. Screen Recording adds the previews.

---

**Next:** [Widgets and Panels](widgets.md) · **Related:** [Styles and Colors](styles-and-colors.md), [Hidden Bar](hidden-bar.md) · [All pages](README.md)
