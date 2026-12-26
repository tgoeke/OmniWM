# Thin Lines at the Screen Edges

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## Why You May See a Thin Line

OmniSpaceWM does not close or minimize the windows of a hidden workspace. It moves them almost completely off the display. One point, the smallest layout unit in macOS, stays on the screen. Without a cover, you would see it as a thin line at the left or right edge.

The same happens to columns that you have scrolled out of view.

OmniSpaceWM looks for an edge with no other display beside it. If a display has neighbors on both sides, its hidden windows can sit at the outer edge of another display. This is normal.

## Edge Masks

An **edge mask** is a black strip, one point wide, that covers this line. OmniSpaceWM draws one on the left and right edges of each display. Portrait displays can also have them at the top and bottom. Masks are not drawn on a display that is showing a native fullscreen window.

On a light background, you may notice the black strip itself.

| Setting, in **Settings > Mouse & Trackpad** | Default | What it does |
| --- | --- | --- |
| **Show Parking Edge Masks** | On | Draws the black strips. Turn it off to see the slivers of the hidden windows instead |
| **Niri Edge Navigation** | On | Lets you click a screen edge to go to the next column in that direction. If **Focus Follows Mouse** is on, holding the pointer there also works |

Turning off the masks does not turn off edge navigation. If the view moves when you click at the very edge of a display, turn off **Niri Edge Navigation**.

If OmniSpaceWM stops unexpectedly, hidden windows can be left at an edge. See [OmniSpaceWM Crashed or Stopped Responding](start-problems.md#omnispacewm-crashed-or-stopped-responding).

A way to hide windows without this line is [planned](planned.md).

---

**Next:** [Bring Back the Windows of an App](reopened-apps.md) · **Related:** [Problems with Displays](display-problems.md), [Use Workspaces](workspaces.md) · [All pages](README.md)
