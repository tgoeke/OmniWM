# App Rules

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

An **app rule** tells OmniSpaceWM to treat certain windows differently. You do not need any to begin with. Add one when an app keeps behaving in a way that you do not want.

OmniSpaceWM comes with 13 rules. They set minimum sizes for apps that work badly when squeezed. Deleting one removes that protection.

## Make a Rule from a Window

1. Click the window that you want to change.
2. Open the status menu and choose **App Rules**.
3. In **Focused Window Inspector**, click **Refresh**. Check that it shows the right app.
4. Click **New Rule from Focused Window**.
5. Check what the rule matches. The inspector fills in the window title, which can be a document name or a message subject. Clear it unless you need it. It makes the rule narrow, and it is saved in `settings.luau` and your backups, and shown by `osctl query rules`.
6. Choose what the rule does.
7. Finish with **Add** for a new rule, or **Save** (Command + S) when you edit an existing one.

## What a Rule Can Do

A rule can use a workspace or a scratchpad, not both.

| Control | Effect |
| --- | --- |
| Layout | **Automatic** lets OmniSpaceWM decide. **Tile** puts the window in the layout. **Float** lets it sit freely above the others |
| Assign to Workspace | Usually opens a matching window on a chosen workspace, if OmniSpaceWM manages no other window of that app yet. **Apply to Every New Matching Window** extends this to later windows. A window that belongs to another window, or replaces one, can stay with it |
| Assign to Scratchpad | Puts each new matching window in a scratchpad, a hidden slot that you show with a shortcut |
| Initial Container Primary Span | The starting width of a new column, as a percentage. On a display that scrolls vertically, it is the height |
| Minimum Width, Minimum Height | Stops the layout from making the window smaller than this |
| Keep Matching Windows Bright | Leaves the window out of **Dim Inactive Windows** |
| Border Placement | Draws the focus border above or below the window |
| Pass Through Shortcuts | Sends chosen shortcuts to the app instead of to OmniSpaceWM while the window has focus |

## When Rules Seem Not to Work

- **Two rules match.** For each setting, the more specific rule wins. If they are equally specific, the higher one in the list wins. Drag rules to reorder them. **Pass Through Shortcuts** is different: it adds up the keys of every matching rule. To stop passing a key through, remove it from all of them.
- **The window was already open.** Rules place new windows. They do not move a window that OmniSpaceWM already manages. To apply rules to it now, see `osctl rule apply` under [Useful Commands](command-line.md#useful-commands).
- **You floated or tiled the window by hand.** Your choice beats the rule. Toggle floating again to clear it.
- **A reopened app ignores its workspace rule.** If **Restore Windows of Reopened Apps** is on, a returning window's saved place comes before the rule.

You can also write rules under `appRules` in `settings.luau`. **App Rules** in Settings is safer, because it checks each rule as you build it.

---

**Next:** [Add Your Own Script](init-script.md) · **Related:** [Windows Do Not Tile](tiling-problems.md), [Bring Back the Windows of an App](reopened-apps.md), [Let a Window Float](floating-windows.md) · [All pages](README.md)
