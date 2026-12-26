# Windows Do Not Tile

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

**If no app tiles,** open the status menu.

- **Enable "Displays have separate Spaces"** means that OmniSpaceWM has paused. Save your work, because the fix closes your apps: turn that setting on in **System Settings > Desktop & Dock > Mission Control**, then log out and back in.
- **Issues Detected** may show "Accessibility access required". See [Permission Problems After an Update](permission-problems.md).
- You may be on an extra macOS desktop. OmniSpaceWM manages windows only on the desktops that are showing. Keep one regular macOS desktop per display.

**If one window does not tile,** it is probably floating. Dialogs and some small windows float on purpose.

1. Click the window.
2. Open the command palette and run **Toggle Focused Window Floating**. Run it again to undo it.
3. If the app does this every time, open **App Rules** from the status menu. Click **Refresh** in **Focused Window Inspector** to see how OmniSpaceWM treats the window. **New Rule from Focused Window** starts a rule, where **Layout** can be **Automatic**, **Tile** or **Float**.

**If a window tiles but does not fit its space,** the app may have a minimum size. OmniSpaceWM cannot make it smaller than the app allows.

---

**Next:** [Focus or Pointer Jumps](focus-problems.md) · **Related:** [App Rules](app-rules.md), [Let a Window Float](floating-windows.md), [Permission Problems After an Update](permission-problems.md) · [All pages](README.md)
