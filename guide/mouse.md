# Use the Mouse

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

You can move and resize tiled windows with the mouse. To focus windows with it, see [Focus Follows the Mouse](choose-and-move-windows.md#focus-follows-the-mouse).

## Drag a Tiled Window

Drag a window by its title bar. Other windows make room while you move, so you can see where it will land. Let go to drop it. OmniWM's documentation calls this **macOS Fusion**. There is no switch. It is always available.

In Niri, on a landscape display:

| To do this | Drag to |
| --- | --- |
| Put it beside another window | The left or right third of that window. Wait for the gap |
| Stack it above or below another window | The middle third of that window. Wait for a thin hint line |
| Reach windows off the screen | The left or right edge of the display, and hold. The strip scrolls |
| Take a window out of a stack | Sideways, out of the column |
| Move it to another display | Across the edge onto that display |
| Change your mind | Back to where it started |

On a portrait display, the directions turn with the strip.

In Dwindle, drop on the middle of a tile to swap with it. Drop near its edge to be inserted beside it.

Escape does not cancel a drag. Move the window back, or drop it and press Option + Command + Z.

macOS has its own window tiling, which reacts when you drag a window to a screen edge and gets in the way. If it is on, **Settings > Layouts > Niri** lists what to turn off, with an **Open Desktop & Dock Settings** button.

If Screen Recording is on, OmniSpaceWM can show pictures while you drag. Dragging works without it.

## Drag from Anywhere Inside a Window

This is off by default. Choose a key that you do not use for clicking in your apps, because OmniSpaceWM takes those clicks.

In **Settings > Mouse & Trackpad > Mouse & Focus**, choose a **Left-Drag Move Modifier**. A modifier is a key such as Option or Command that you hold. Then hold it and drag anywhere in a tiled window to move it. **Right-Drag Resize Modifier** does the same for resizing.

## Resize and Double-Click

Drag an edge or corner of a tiled window to resize it. The windows around it adjust. Hold Option to resize around the center. Double-clicks are shortcuts:

| Double-click | In Niri | In Dwindle |
| --- | --- | --- |
| Title bar | The column goes to full width, or back | OmniSpaceWM fullscreen on or off |
| Left or right edge | That side stretches to the edge of the display, or back | The window expands toward that edge, or back |
| Top or bottom edge of a stack | The stack becomes tabs, or the tabs become a stack | The window expands toward that edge, or back |

## Scroll the Strip with a Mouse Wheel

Hold Option + Shift and turn the wheel to scroll through Niri columns. To use other keys, change **Mouse scroll modifier** in the details of **Scroll columns**, under **Settings > Mouse & Trackpad > Trackpad**. If you turn off **Scroll columns**, the wheel no longer scrolls the strip.

To switch workspaces with the wheel, point at the OmniSpaceWM button or the workspaces on OmniSpaceWM's bar, or at OmniSpaceWM's icon in the macOS menu bar. Roll down for the next workspace and up for the previous one. There is no setting to turn this off.

---

**Next:** [Use Trackpad Gestures](trackpad.md) · **Related:** [Move Between Displays](move-between-displays.md), [Thin Lines at the Screen Edges](hidden-windows.md) · [All pages](README.md)
