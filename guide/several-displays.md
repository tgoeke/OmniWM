# Use Several Displays

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

OmniSpaceWM's settings use both "display" and "monitor". They mean the same thing: one screen, whether built in, external or an iPad used as a screen.

## Each Display Shows Its Own Workspace

- Each display shows one workspace at a time. With four displays, you can see up to four workspaces at once.
- Switching workspace on one display leaves the others alone.
- A workspace is on one display at a time. It is never shown on two.
- Every workspace has a **home display**, the display it normally appears on.

One display is always the active one. It holds the **focused** window, and most shortcuts act on that window or that display.

When you press Option + 1 to Option + 9, OmniSpaceWM shows that workspace **on its own display** and moves focus there. It does not bring the workspace to the display you are looking at. If the workspace is already visible on another display, only the focus moves.

## Give Every Display a Workspace

A display needs at least one workspace whose home is that display. Without one, OmniSpaceWM has nowhere to put a window that you send there.

A new settings file has nine workspaces. Workspaces 1 to 5, 8 and 9 belong to Main, and 6 and 7 to Secondary. So a third or fourth display starts with no workspace. The easiest way to give it one is the assistant below. To change one home yourself:

1. Open **Settings > Workspaces**.
2. Click the pencil button beside a workspace, or the plus button in the **Workspace Configurations** header to add one.
3. Choose a **Home Monitor** and click **Save** (or **Add** for a new workspace).

[Choose the Order of Your Displays](display-order.md) explains the choices in that list.

## Set Up Two or More Displays

With two or more displays connected, an assistant, **Monitor Setup**, opens after the [Welcome window](choose-a-setup.md#the-welcome-window) closes. It appears over **Settings > Displays** and starts with **Arrange Displays in macOS**, step 1 of 4.

1. **Arrange Displays in macOS.** OmniSpaceWM suggests placing your displays corner to corner in System Settings, like a staircase, so that hidden windows do not show on a neighboring display. A real desk rarely looks like that. To keep your arrangement, turn on **I arranged the displays like the staircase above** and continue. OmniSpaceWM never moves displays for you. Without the staircase, you may see [thin slivers of hidden windows](hidden-windows.md).
2. **Match your desk.** Drag the tiles to where the displays really are. **Show Numbers on Screens** helps you tell them apart.
3. **Give every display a workspace.** The assistant does not finish until each one has at least one. Which workspace goes where is up to you, and you can change it later.
4. **Choose how the pointer crosses** between displays, called Mouse Warp.

Nothing is saved until you click **Finish**. OmniSpaceWM then remembers this arrangement for this set of displays. With a smaller set, it uses the smallest saved arrangement that includes all connected displays. If there is none, it follows macOS. The assistant opens by itself only once. Run it again the first time you connect a new set of displays, from **Settings > Displays > Arrangement > Run Monitor Setup…**.

To go back to following macOS everywhere, open **Settings > Displays** and set **Arrangement** to **Use macOS Arrangement**.

## Which Display Counts as "Left" or "Above"

OmniSpaceWM uses an arrangement to decide which display is next in each direction. Choose it in **Settings > Displays > Arrangement**, under **OmniSpaceWM Routing Arrangement**:

- **Use macOS Arrangement** (the default) follows the positions in macOS System Settings.
- **Custom Arrangement** uses a separate grid of tiles, one for each display. Drag the tiles to match your desk. Only displays in the same row or column are neighbors, so a tile that touches only diagonally cannot be reached.

A custom arrangement does not move any display in macOS. OmniSpaceWM saves one for each set of connected displays. A smaller set, such as after you unplug one display, uses a saved arrangement that includes all its displays. If there is none, OmniSpaceWM follows macOS.

---

**Next:** [Move Between Displays](move-between-displays.md) · **Related:** [Choose a Setup](choose-a-setup.md), [Use a Portrait Display](portrait-displays.md), [Problems with Displays](display-problems.md) · [All pages](README.md)
