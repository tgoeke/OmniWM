# Choose the Order of Your Displays

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

You can tell OmniSpaceWM which display comes first, second and so on. Then your workspaces find a display wherever you are.

## What a Rank Is

A **rank** is a place in the order of your displays. The home display of a workspace can be a **role**, which means "whichever connected display is first, second, third" and so on, or one particular display.

| Home Monitor choice | Meaning |
| --- | --- |
| **Main** | The first connected display |
| **Secondary** | The second |
| **Tertiary** | The third |
| **Rank 4** to **Rank 8** | The fourth to the eighth |
| A display's name | That display only |

Ranks 4 to 8 are an addition of this remix. The list shows one of them if you have that many displays connected, or that many listed under **Monitor Roles**, or if the workspace already uses it.

With no order of your own, Main is the main display of macOS, and the others follow from left to right. Moving a display in macOS can therefore change its rank.

## Choose the Order Yourself

1. Open **Settings > Displays > Arrangement** and find **Monitor Roles**.
2. Choose a display from **Add Monitor**. Repeat for each display.
3. Use the up and down arrows to set the order. Each row shows the role it has now.

The first connected display in the list becomes Main, the next becomes Secondary, and so on. Connected displays that are not in the list come after the ones that are.

This changes only OmniSpaceWM's idea of Main. It does not change the main display in macOS.

## One List for the Desk and for Traveling

Disconnected displays stay in the list and are skipped. The ones below them move up.

For example, suppose the list holds displays A, B, C and D from a desk, then the built-in display, then portable display P:

| Role | At the desk, lid closed | Traveling with P |
| --- | --- | --- |
| Main | A | Built-in |
| Secondary | B | P |
| Tertiary | C | No display |
| Rank 4 | D | No display |

A workspace whose role has no display is not lost. Until its own display is available, it uses the connected display nearest to its last known position, or else the first one from the left. A workspace that you moved to another display stays there while that display is connected.

## Role or Named Display?

- **A role** adapts when displays change. It suits a Mac that moves between places.
- **A named display** always means that display. While it is away, the workspace shows **(Disconnected)** as its home and uses another display.

macOS gives each display an identifier. It can change when you use a different port or cable, even for the same display. OmniSpaceWM then sees a new display:

- **For a named home,** choose the display again in **Settings > Workspaces**.
- **For Monitor Roles,** the old row shows **(Disconnected)** and the rows below it move up. Remove the old row, add the display again and move it back into place.

## Ranks in the Settings File

> [!WARNING]
> One invalid value makes OmniSpaceWM reject the whole file, so [make a backup](backup.md#make-a-backup) first. **Never copy a file with a `rank` to the official OmniWM.** Its releases, including 0.9.7, reject the whole file.

You can also edit the [settings file](settings-file.md). To put a workspace on the fourth display, find its row in `workspaces` and change only the `monitorAssignment` value. Keep the rest of the row, because OmniSpaceWM rejects an incomplete one:

```lua
monitorAssignment = { type = "rank", rank = 4 },
```

The number must be from 4 to 8. For the first three, use `main`, `secondary` or `tertiary` as the type.

---

**Next:** [Unplug, Dock and Travel](travel.md) · **Related:** [Use Several Displays](several-displays.md), [Edit the Settings File](settings-file.md) · [All pages](README.md)
