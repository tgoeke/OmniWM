# Move Between Displays

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## Shortcuts for Displays

| Action | Default shortcut |
| --- | --- |
| Focus Next Monitor in Order | Control + Command + Tab |
| Focus Last Active Monitor | Control + Command + Backtick |
| Focus Previous Monitor in Order | None |
| Go to workspace 1 to 9, on whichever display it is | Option + 1 to Option + 9 |
| Send the focused window to workspace 1 to 9, on whichever display it is | Option + Shift + 1 to Option + Shift + 9 |
| Move Focused Window to Monitor on Left, on Right, Above or Below | None |
| Move Workspace to Monitor on Left, on Right, Above or Below | None |

"In order" follows the positions in macOS, from left to right by each display's left edge. If two displays share a left edge, the higher one comes first. After the last display, it starts again at the first. Neither your [Monitor Roles](display-order.md) nor a custom arrangement changes this.

To give an action a shortcut, open **Settings > Keyboard Shortcuts** and search for its name.

## Move the Focus

- **To any display:** press Control + Command + Tab until you reach it. This also works when the display's workspace is empty.
- **Back to the previous display:** press Control + Command + Backtick.
- **With the arrow shortcuts:** turn on **Focus Across Monitor at Edge**. Option + an arrow key then continues onto the next display after the last window in that direction. It does nothing if the workspace shown there has no tiled window. A **tiled** window is one that OmniSpaceWM positions for you.

## Move a Window to Another Display

- **To a numbered workspace:** press Option + Shift + the workspace number. The window goes to that workspace, wherever it is.
- **With the arrow shortcuts:** turn on **Move Window Across Monitor at Edge**. Option + Shift + an arrow key first moves the window within its workspace. At the edge, the next press sends it to the neighboring display, and the focus follows.
- **Straight to the next display:** give a shortcut to **Move Focused Window to Monitor on Left** (or Right, Above, Below). It works from any position and does not need the setting above.
- **With the mouse:** drag the window by its title bar onto the other display and release it.

When a window arrives in a scrolling (Niri) workspace by the arrow shortcuts or a **Move Focused Window to Monitor** command, it joins the nearest column by default. To give it its own column instead, turn off **Stack Moved Window Into Adjacent Column** in the Niri layout settings.

After Option + Shift + number, you normally stay where you are. Press Option + the same number to go to the window, or turn on **Follow Window to Monitor**.

## Move a Whole Workspace

**Move Workspace to Monitor on Left** (or Right, Above, Below) moves the current workspace and all its windows to the neighboring display.

This is temporary. It does not change the workspace's home display. OmniSpaceWM can return the workspace to its home when settings are applied or the app restarts. To make the move permanent, change the home display in **Settings > Workspaces**.

OmniSpaceWM refuses the move in some situations, for example while a window in that workspace is in macOS fullscreen.

## Settings for Several Displays

These are in **Settings > Displays > Behavior**. The first four also have tiles under **CONTROLS** in the status menu, with the short names shown.

| Setting | Name in the menu | Default | What it does |
| --- | --- | --- | --- |
| **Focus Across Monitor at Edge** | Focus Edge | Off | Arrow focus continues onto the next display |
| **Move Window Across Monitor at Edge** | Move Edge | Off | Arrow moves continue onto the next display |
| **Follow Window to Monitor** | Follow Monitor | Off | After you send a window or column to another workspace, focus goes with it |
| **Mouse Warp** | Mouse Warp | On | Moves the pointer to the matching edge of the neighboring display |
| **Line Up Displays** | Not in the menu | Proportionally | Sets where along the edge the pointer arrives |
| **Constrain Cursor to Arrangement** | Not in the menu | Off | Keeps the pointer inside the custom arrangement. Available only with Mouse Warp and **Custom Arrangement** |

---

**Next:** [Choose the Order of Your Displays](display-order.md) · **Related:** [Use Several Displays](several-displays.md), [Use Workspaces](workspaces.md), [Use the Mouse](mouse.md) · [All pages](README.md)
