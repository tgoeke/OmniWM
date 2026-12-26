# Put Windows in a Stack or Tabs

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Several windows can share one place. How that works depends on the [layout](layouts.md) of the workspace.

## Stacks and Tabs in Niri

A column can show its windows in two ways:

- **Stack:** all windows are visible, one above another.
- **Tabbed:** one window is visible and uses the full height. The others wait behind it.

To make a stack, focus a window that is alone in its column and press Option + Shift + Left Arrow or Right Arrow. It joins the column on that side.

To turn the stack into tabs, press Option + T. A narrow strip of markers, called the tab rail, appears at the left edge. Each marker is one window. Click a marker, or press Option + Up Arrow or Down Arrow, to change the visible window. Press Option + T again to go back to a stack.

To take a window out, press Option + Shift + Left Arrow or Right Arrow.

The look of the tab rail is set in **Settings > Appearance > App & Motion**:

- **Tab Rails:** **Beside Windows** (the default), **Over Windows** or **Hidden**.
- **Show app icons in tab rails** replaces the markers with icons.
- **Tab Rail Position:** **Left** (the default) or **Top**. Top shows a row of tabs with icons and titles above the windows, and takes 32 points of height. Titles need Screen Recording. Without it, tabs usually show the app name.

## Tabs in Dwindle

In Dwindle, one tile can hold a group of windows as tabs. There is no separate shortcut to make a group.

| Do this | What happens |
| --- | --- |
| Option + Shift + an arrow, on a single window | It joins the tile on that side as a tab. With no tile there, it moves to that edge of the workspace |
| Option + Shift + an arrow, on a grouped window | Only the visible tab leaves the group, to that side |
| Option + Down Arrow or Up Arrow | Next or previous tab. At the end of the group, focus tries the tile below or above |
| Control + Option + Shift + Left or Right Arrow | The whole tile or group swaps with its neighbor |

To move a tab from one group to another, take it out first. Then move it toward the other group.

---

**Next:** [Let a Window Float](floating-windows.md) · **Related:** [Choose, Move and Close Windows](choose-and-move-windows.md), [Use the Mouse](mouse.md) · [All pages](README.md)
