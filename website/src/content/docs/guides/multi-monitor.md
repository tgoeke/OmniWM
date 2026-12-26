---
title: Multi-Monitor Setup
description: Configure display placement, OmniWM routing, workspace homes, and mouse warp for a multi-monitor desk.
sidebar:
  order: 4
---

## Two display maps for two jobs

OmniWM uses two display maps that do different work — the macOS arrangement handles technical window placement, while the OmniWM routing map decides where directional actions go.

1. Open **System Settings > Displays > Arrange**. Put the physically largest or widest display at the bottom. Place the next smaller display above and to its right so its bottom-left corner touches the lower display's top-right corner. Continue the same staircase for every additional display. This macOS map is a technical arrangement used for actual window placement; it does not need to look like your desk.
2. Open **OmniWM Settings > Displays** and arrange the OmniWM routing map to match where the displays really sit on your desk. Tiles can be separated by empty grid cells, but every display must remain connected through a chain of shared rows or columns. A diagonal-only tile is disconnected and cannot exchange directional focus, window moves, or mouse warp.
3. Assign at least one workspace to every connected display. Window moves between displays need a destination workspace, so the setup assistant will not finish while a display is uncovered. You can reassign an existing workspace or explicitly add one for that display.
4. Leave **Mouse Warp** turned on for the recommended experience. It lets the pointer cross between displays according to the real-desk OmniWM map even though macOS uses the staircase.

## The Monitor Setup assistant

The setup assistant opens automatically when OmniWM first sees multiple displays. To review or redo it later, choose **Run Monitor Setup…** in **Settings > Displays**. The assistant's **Show Numbers on Screens** action helps match each physical display to its tile. Routing, workspace-home, and Mouse Warp changes remain drafts until you finish the assistant. If the display ranking or the workspaces in your settings change meanwhile, the assistant uses the changed ones, and the last step returns to the workspace homes, so that you can check them again. Workspace changes that you made in the assistant are discarded if the saved workspaces changed.

## Remembered arrangements

With **Custom Arrangement** selected, OmniWM remembers a routing grid for each set of connected displays. Your laptop can sit below an external display at home and beside another display at work; reconnecting either set restores its saved grid. Display resolution and macOS placement do not choose a different arrangement.

An exact saved set takes priority. Otherwise, OmniWM inherits the smallest saved arrangement that includes every connected display, using only the connected displays' positions. The first saved arrangement wins a tie. If no arrangement covers the set, or the selected grid is invalid for the remaining displays, routing follows macOS.

Editing or resetting the grid, or finishing the setup assistant, saves an arrangement for exactly the connected displays. Editing an inherited grid creates a separate arrangement for that subset and leaves its larger source unchanged. Connecting or disconnecting displays and opening Settings never save an arrangement. Explicitly selecting **Custom Arrangement** creates an initial arrangement only when no saved arrangement covers the connected set.

Workspace homes and other per-monitor settings are separate from these saved routing arrangements. See [`routing` in the Settings Reference](/config/settings-reference/#routing) for the configuration format.

## Per-monitor behavior

Layout behavior follows each display rather than one global setting: monitors using horizontal orientation show Niri columns that scroll left and right, while vertical orientation shows rows that scroll up and down. See [Layout Modes](/guides/layouts/).

Three settings shape how focus and windows travel between displays:

- **Focus Across Monitor at Edge** (`focus.crossesMonitorAtEdge`) lets directional focus continue to the adjacent routed display when it reaches a layout edge. It is off by default.
- **Move Window Across Monitor at Edge** sends a window beyond a workspace edge to the adjacent routed display and always follows it. The dedicated `Move Window to Left / Right / Up / Down Monitor` actions work independently of this setting: they send the focused window directly to the current workspace on the adjacent routed display and do not wrap when no monitor exists in that direction.
- **Follow Window to Monitor** controls whether focus follows ordinary window or column transfers to another workspace, including the dedicated monitor-move actions. When it is off, those transfers leave you in the source workspace; edge-crossing moves always follow.

## Monitor roles

A workspace's home can be **Main**, **Secondary**, **Tertiary**, or a specific display. By default Main is the display with the macOS menu bar and Secondary and Tertiary are the next displays in arrangement order, which leaves you no say over which of two external displays plays which role.

The **Monitor Roles** list in **Settings > Displays** fixes that. Add displays with **Add Monitor** and reorder them with the arrows: the highest-ranked connected display becomes Main, the next becomes Secondary, the third becomes Tertiary, and unranked displays follow after them. Disconnected entries stay in the list and are skipped, so ranking `DELL, LG, Built-in` gives the two externals the Main and Secondary roles at your desk and hands Main back to the built-in display when you unplug. The Quake terminal's **Main Monitor** option follows the same Main. Leave the list empty to keep the default behavior. See [`monitors` in the Settings Reference](/config/settings-reference/#monitors) for the configuration format.

**Unreleased**: when you build from `main`, a workspace's home can also be **Rank 4** to **Rank 8**, for the fourth to eighth connected display in the same order. **Settings > Workspaces** offers as many ranks as you have ranked or connected displays, whichever is larger, and always shows the rank a workspace already uses. When the fourth or a later display has no workspace, the setup assistant adds one with that rank instead of pinning it to the specific display. With an empty **Monitor Roles** list, ranks follow the position of the displays in the macOS arrangement, so moving a display there can change its rank. Rank your displays to keep the order fixed.

One list can cover several places. For example, rank four desk displays first, then the built-in display and three portable ones. At the desk, Rank 4 is the fourth desk display. Away from it, the built-in display becomes Main and Rank 4 is the third portable display, with no settings to change.

:::note
A **specific display** home follows that display's UUID, not its name. macOS assigns that UUID when the display connects, and can give the same panel a different one when the connection path changes, such as a different port. The workspace then shows **(Disconnected)** in **Settings > Workspaces**, and switching to it picks the display nearest the workspace's last position until you pick the display again. If the display returns with the UUID it had before, the workspace finds it again with nothing to do.

**Main**, **Secondary** and **Tertiary** are more forgiving but not immune. A role stores no UUID, and a ranking entry whose display is not connected is skipped. If a ranked display returns under a new UUID, that entry is skipped and everything below it moves up a role, so remove the disconnected entry, add the display again, and put it back at the rank you want.

Tertiary needs three connected displays, counting the built-in one, and Rank 4 needs four. A workspace pinned past the last role has no home until another display is attached. Until then, it uses the display nearest its last position.
:::

## Workspaces and their home monitor

Every workspace has a **Home Monitor**, and every connected display needs at least one workspace assigned to it for cross-display window moves to have a destination. The `Move Workspace to Monitor on Left / Right / Above / Below` actions target the active workspace and intentionally use the same temporary runtime override as `omniwmctl workspace move-to-monitor --force` — they do not rewrite the workspace's Home Monitor or swap workspaces, and unsafe fullscreen, hidden-app, scratchpad, or focus states still block the move. See the [CLI reference](/reference/cli/overview/) for the scripted equivalent.

:::note
The monitor-related shortcuts (`Focus Next Monitor in Order`, `Focus Last Active Monitor`, and the move actions above) are listed with their defaults in [Keyboard Shortcuts](/guides/keyboard-shortcuts/).
:::
