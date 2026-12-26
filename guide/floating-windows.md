# Let a Window Float

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

A floating window sits above the tiled windows, and you move and size it by hand. OmniSpaceWM lets some windows, such as dialogs, float on its own.

## Float One Window

1. Focus the window.
2. Press Control + Option + Space to open the command palette, then Command + 4 for its commands.
3. Type `floating`, select **Toggle Focused Window Floating** and press Return.

You can now move and size the window freely. Run the same command to tile it again. There are two other ways:

- Right-click the window's icon in the workspace bar and choose **Float Window** or **Tile Window**.
- Give the command a shortcut in **Settings > Keyboard Shortcuts**. It has none by default.

To make an app always float or always tile, use an [app rule](app-rules.md).

## Find Floating Windows Again

| Command | Default shortcut | Use it when |
| --- | --- | --- |
| Raise All Floating Windows | Option + Shift + R | Floating windows are hidden behind others |
| Toggle Floating/Tiled Focus | None | You want to jump between floating and tiled windows |
| Rescue Off-Screen Floating Windows | None | A floating window has gone off the edge of the display |

---

**Next:** [Choose a Layout](layouts.md) · **Related:** [Keep Windows in a Scratchpad](scratchpads.md), [App Rules](app-rules.md), [Find a Missing Window](missing-window.md) · [All pages](README.md)
