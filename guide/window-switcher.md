# Window Switcher

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

The macOS Command + Tab switches between apps. The OmniSpaceWM window switcher switches between individual windows, with a picture of each. It is **off by default**.

If you use AltTab or a similar app, turn off its matching shortcuts first.

**Turn it on:** **Settings > Window Switcher > Enable Window Switcher**. Two things change:

- Command + Tab opens this switcher in place of the macOS one.
- Option + Tab opens it too. By default OmniSpaceWM uses Option + Tab for **Focus Previously Focused Window**, so the two overlap, and the switcher is expected to win. Set **Option-Tab** to **Disabled** here if you want to keep that command.

## Use It

Hold Command and press Tab. Keep holding Command while you choose, then let go.

| Key | What it does |
| --- | --- |
| Tab, Shift + Tab | Next or previous window |
| Arrow keys | Move between cards and rows |
| Release Command or Option, or press Return | Go to the selected window |
| S | Change which workspaces are included |
| W | Close the selected window. This closes the real window |
| Escape | Cancel and stay where you were |

A quick press and release switches back and forth between your two most recent windows.

## Which Windows It Shows

Each shortcut has its own scope, which means the set of windows it lists.

| Scope | Windows listed |
| --- | --- |
| **Active Workspace** | The workspace you are using. Default for Command-Tab |
| **Visible Workspaces** | The workspace showing on each display |
| **All Workspaces** | Every managed window. Default for Option-Tab |
| **Last Used Scope** | Whatever you last chose with S |
| **Disabled** | OmniSpaceWM does not use this shortcut |

Setting **Command-Tab** to **Disabled** gives you the macOS app switcher back.

## Other Settings

| Setting | What it does | Default |
| --- | --- | --- |
| **Window Order** | **Omni Layout** follows the order on screen. **Last Used** puts recent windows first | Omni Layout |
| **Show Switcher Footer** | Shows the scope button and window count | On |

**Permission:** Input Monitoring, which OmniSpaceWM already needs. Screen Recording adds the pictures. If Command + Tab still opens the macOS switcher, open **Settings > Troubleshooting** and look for a warning about keyboard input.

---

**Next:** [Quake Terminal](quake-terminal.md) · **Related:** [Overview](overview.md), [Change a Shortcut](change-a-shortcut.md) · [All pages](README.md)
