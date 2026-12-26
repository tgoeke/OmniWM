# Problems with Displays

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## A Window or Workspace Is on the Wrong Display

- **To move a window,** drag it by its title bar to the other display. The command palette also has **Move Focused Window to Monitor on Left**, **… on Right**, **… Above** and **… Below**. These have no shortcuts by default.
- **To see where a workspace belongs,** open **Settings > Workspaces** and look at its **Home Monitor**. That can be a role, such as Main or Secondary, or one specific display.
- **If the home says (Disconnected),** macOS may have given the display a new identity, for example after you used a different port. Pick the display again.
- **If the roles are in the wrong order,** open **Settings > Displays** and set the order in **Monitor Roles**. The first connected display in the list is Main, the next is Secondary, then Tertiary, then Rank 4 and so on. Disconnected displays are skipped.
- **If a display has no workspace,** windows cannot be moved to it. Give it one in **Settings > Workspaces**.

You do not need to change the display arrangement in macOS to fix any of these.

## After a Display Change

[Unplug, Dock and Travel](travel.md) says what to expect when displays come and go. If something looks wrong:

- Displays that connect one at a time can cause several moves. Wait until they are all on.
- The workspace that was showing on a display may not be the one that shows when it returns. The workspace is still there, so switch to it.
- If the second display disconnects, the third becomes Secondary for the time being. The second gets that role back when it returns.
- A row of columns on a wide display becomes a set of rows on a portrait display.
- If one display does not come back to its old role, see [A Window or Workspace Is on the Wrong Display](#a-window-or-workspace-is-on-the-wrong-display).

If windows are still wrong after everything has settled, [record it](osrec.md#record-a-layout-problem), then quit and reopen OmniSpaceWM.

## Thin Strips at the Screen Edge

A very thin strip is normal, so keep the edge masks on. OmniSpaceWM hides a window by moving it past the edge of a display, and one point of it stays on the screen. [Thin Lines at the Screen Edges](hidden-windows.md) explains this and the black strip that covers it.

A wider strip can appear if the Dock is always visible on that edge. The health list then says "Fixed Dock detected". You can turn on automatic hiding for the Dock, or move it to another edge.

## Known Limits

| Limitation | What you can do |
| --- | --- |
| Arrow focus does not cross to a workspace with no tiled windows | Use Control + Command + Tab |
| Roles stop at the eighth display | Choose further displays by name as the home display |
| A display can count as new after a change of port or cable | Choose it again in **Workspaces** or **Monitor Roles** |
| Reopened windows are normally restored for two minutes only | Reopen the app promptly. A [restart](reopened-apps.md#the-two-minute-limit) can extend this |
| Moving a workspace to another display is temporary | Change its home display |

---

**Next:** [A Shortcut Does Nothing](shortcut-problems.md) · **Related:** [Unplug, Dock and Travel](travel.md), [Choose the Order of Your Displays](display-order.md), [Use Several Displays](several-displays.md) · [All pages](README.md)
