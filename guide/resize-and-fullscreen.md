# Resize a Window or Fill the Display

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## Resize a Window

| Keys | In Niri, on a [landscape display](portrait-displays.md) | In Dwindle |
| --- | --- | --- |
| Option + Period | Next preset column width: one third, half, two thirds | Next preset share of the split |
| Option + Comma | Previous preset width | Previous preset share |
| Option + Minus or Equals | Column narrower or wider by 5% of the display | No action |
| Option + Shift + Minus or Equals | Window shorter or taller within its stack | No action |
| Option + Shift + F | Column takes the full width. Press again to go back | No action |
| Control + Option + F | Column grows into the free space on screen | No action |
| Control + Option + R | Window height in the stack returns to automatic | No action |
| Option + Shift + B | All columns return to the default width | All splits become equal |

You can also drag the edge of a window. Dwindle has its own grow and shrink commands, but they have no default shortcuts.

The step size is **Resize Increment** in **Settings > Layouts**, on the **Niri** and **Dwindle** tabs. The preset widths are under **Container Primary Span Presets** on the **Niri** tab. Some apps refuse to go below a minimum size, so a window may stop shrinking early.

## Two Kinds of Fullscreen

| | OmniSpaceWM fullscreen | macOS fullscreen (native fullscreen) |
| --- | --- | --- |
| How to start | Option + Return | The green button of the window, the fullscreen button in many video players, or **Toggle Native Fullscreen** (no default shortcut) |
| What you see | The window fills the display on the same workspace | macOS moves the window to a new, temporary Space |
| Layout | Keeps its place on the workspace | Leaves the tiled layout until you exit |
| How to leave | Option + Return again | The green button, the same command again, or usually Escape for video |

Use OmniSpaceWM fullscreen for everyday work, because workspace shortcuts and the layout keep working around it. Choose macOS fullscreen when an app needs it. A window in macOS fullscreen cannot be shown from a scratchpad until you exit fullscreen. For what you see on the workspace meanwhile, see [While a Window Is in Native Fullscreen](spaces-and-fullscreen.md#while-a-window-is-in-native-fullscreen).

In Dwindle, a new tiled window on the same workspace ends OmniSpaceWM fullscreen, so that the new window is visible.

---

**Next:** [Put Windows in a Stack or Tabs](stacks-and-tabs.md) · **Related:** [Choose a Layout](layouts.md), [Use the Mouse](mouse.md), [macOS Desktops and Fullscreen](spaces-and-fullscreen.md) · [All pages](README.md)
