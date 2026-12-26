# Unplug, Dock and Travel

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## Where Windows Go

Windows belong to workspaces. When a display goes away, its workspaces move to the displays that are left. Their windows go with them. Nothing is closed, and no window changes workspace. OmniSpaceWM [chooses the display](display-order.md#one-list-for-the-desk-and-for-traveling).

**Before you travel,** connect each new display once and add it to **Monitor Roles**, because **Add Monitor** lists only connected displays. Check that the list includes all the displays you carry.

## When You Disconnect a Display

1. OmniSpaceWM reacts shortly after macOS reports the change.
2. The remaining displays take their new ranks.
3. Workspaces from the missing display move to a remaining one.
4. Each remaining display still shows only one workspace. The workspace with your focused window is chosen first for its display.

You may think windows are missing. They are usually in a workspace that is not showing. Press Option + the workspace number, from 1 to 9, or Option + Shift + O to open **Overview**, which covers all workspaces. If that does not help, see [Find a Missing Window](missing-window.md).

## When You Reconnect

If the displays come back one at a time, workspaces can move more than once. Wait until every display is on before you start rearranging.

Workspaces return to their home displays. One that you [moved to another display yourself](move-between-displays.md) can stay there while that display is connected. OmniSpaceWM remembers which workspace was visible when a display was disconnected, and tries to show it again. If another one appears, switch to the one you want.

## Common Situations

| What you do | What to expect |
| --- | --- |
| Undock and open the lid | All workspaces gather on the built-in display. One shows at a time |
| Connect travel displays | They take ranks in the **Monitor Roles** order. Workspaces with those ranks move to them |
| Close the lid with external displays connected | If macOS turns the built-in display off, OmniSpaceWM treats it as a disconnected display |
| Close the lid with no external display | The Mac normally sleeps. The set of displays does not change |
| Return to the desk | Workspaces go back to their home displays, except ones you moved yourself |

---

**Next:** [macOS Desktops and Fullscreen](spaces-and-fullscreen.md) · **Related:** [Problems with Displays](display-problems.md), [Choose the Order of Your Displays](display-order.md), [Find a Missing Window](missing-window.md) · [All pages](README.md)
