# Use a Portrait Display

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

OmniSpaceWM checks the shape of each display. If it is taller than it is wide, the scrolling (Niri) layout turns by 90 degrees. Windows form rows, one above another, and the strip scrolls up and down.

## Shortcuts Turn with the Layout

| Goal | Landscape display | Portrait display |
| --- | --- | --- |
| Go to the next column or row | Option + Left or Right Arrow | Option + Down or Up Arrow |
| Go to the next window in the same column or row | Option + Up or Down Arrow | Option + Left or Right Arrow |
| Stack a window, or take it out | Option + Shift + Left or Right Arrow | Option + Shift + Down or Up Arrow |
| Swap a window with its neighbor in the same column or row | Option + Shift + Up or Down Arrow | Option + Shift + Left or Right Arrow |
| Change the size along the strip | Option + Minus or Equals changes the width | Option + Minus or Equals changes the height |

Two things to know on a portrait display:

- The first row is at the bottom of the strip, so Option + Home goes to the bottom row.
- Control + Option + Shift + Left or Right Arrow does not move a row. Use Control + Option + Home or End, or the **Move Focused Column to Position** commands.

A workspace changes direction when it moves between a portrait and a landscape display. Its windows stay in the workspace, but their sizes and shapes change.

## Choose the Direction Yourself

1. Open **Settings > Displays > Behavior**.
2. Choose the display under **Configure Display**.
3. Under **Monitor Orientation**, set **Orientation Override** to **Horizontal** or **Vertical**. **Auto** follows the shape of the display.

This changes only the layout. It does not rotate the picture.

---

**Related:** [Choose a Layout](layouts.md), [Use Several Displays](several-displays.md), [Keyboard Shortcuts](shortcuts.md) · [All pages](README.md)
