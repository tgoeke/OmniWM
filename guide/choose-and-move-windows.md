# Choose, Move and Close Windows

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

This page covers what you do all day. The shortcuts here are the [defaults](shortcuts.md), and the tables describe a landscape display. On a [portrait display](portrait-displays.md), the directions turn.

## Your First Windows

In the default Niri layout, one window fills the work area. A second one opens in a new column to the right of the focused window. Each new column takes half the width of the display by default.

A third one makes the strip wider than the display, so it scrolls. The first window is not closed or minimized. It is off to the left, and it comes back when you focus it.

## Move Focus

| Do this | What happens |
| --- | --- |
| Press Option + Left Arrow or Right Arrow | The window on that side gets focus. If it is off screen, the strip scrolls to show it |
| Press Option + Up Arrow or Down Arrow | Focus moves within a stack or a group of tabs. In Dwindle, it can also move to the window above or below |
| Press Option + Tab | Focus returns to the tiled window you used before this one, even on another workspace. If you turn on the [window switcher](window-switcher.md), it uses this key too |
| Press Option + Home or End | Focus jumps to the first or last column (Niri) |
| Press Control + Option + 1 to 9 | Focus jumps to that column, counted from the start of the strip (Niri) |
| Click a window | It gets focus |

At the end of the strip, focus stops. Two settings change this:

- **Settings > Layouts > Niri > Infinite Loop Navigation** goes around to the other end.
- **Settings > Displays > Focus Across Monitor at Edge** continues to the next display.

Both are off by default.

**Text editing:** in macOS, Option + Left or Right Arrow moves by one word, and Shift selects by word. While OmniSpaceWM uses these keys, they do not work in your apps. You can [change the OmniSpaceWM shortcuts](change-a-shortcut.md).

## Focus Follows the Mouse

By default you click to focus. To focus the window under the pointer without clicking, turn on **Settings > Mouse & Trackpad > Mouse & Focus > Enable Focus Follows Mouse**. The same section lets you raise the window as well, or choose a **Focus Lock Modifier**: a key that keeps the current focus while you hold it.

## Move a Window

Press Option + Shift + an arrow key. The result depends on the layout.

In Niri, on a landscape display:

| Where the window is | Option + Shift + Left or Right Arrow | Option + Shift + Up or Down Arrow |
| --- | --- | --- |
| Alone in its column | It joins the next column on that side and forms a stack. If the windows cannot fit in one column, the two columns swap places | Nothing |
| In a stack or tabbed column | It leaves and gets its own column on that side | It changes places with its neighbor in the column |

To move a whole column without stacking anything, press Control + Option + Shift + Left Arrow or Right Arrow. Press Control + Option + Home or End to send the column to the start or end of the strip.

If you prefer that a lone window swaps places instead of stacking, turn off **Settings > Layouts > Niri > Stack Moved Window Into Adjacent Column**.

In Dwindle, Option + Shift + an arrow key joins a window with its neighbor as tabs. See [Tabs in Dwindle](stacks-and-tabs.md#tabs-in-dwindle).

You can also drag a tiled window by its title bar. See [Use the Mouse](mouse.md).

## Undo a Layout Change

Press Option + Command + Z to undo the last move, stack, resize or tab change on this workspace. Press Option + Shift + Command + Z to redo it. It does not matter whether you made the change with the mouse or the keyboard.

Each workspace remembers up to 20 changes, until OmniSpaceWM quits. Undo does not reopen a closed window. To change the keys, use the **Undo and Redo** section of **Settings > Layouts > Niri**. They work in Dwindle too.

## Close a Window

Use Command + W or the red button, as in any app. In many apps, Command + W closes one tab, not the window.

OmniSpaceWM also has **Close Focused Window**, without a default shortcut. It presses the window's own close button. The app decides what happens next, so an app that asks about unsaved changes still asks. An app that does not ask may lose them. OmniSpaceWM cannot reopen a closed window.

When a window closes, the remaining windows move to use the space.

---

**Next:** [Resize a Window or Fill the Display](resize-and-fullscreen.md) · **Related:** [Put Windows in a Stack or Tabs](stacks-and-tabs.md), [Use Workspaces](workspaces.md), [Use the Mouse](mouse.md) · [All pages](README.md)
