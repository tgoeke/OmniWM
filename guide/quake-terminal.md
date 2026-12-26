# Quake Terminal

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

A terminal is a window where you type commands. The Quake terminal is one that appears over whatever you are doing, and disappears when you press the same key. The name comes from the drop-down console in the game Quake.

**Open or hide it:** press Option + Backtick (the `` ` `` key, above Tab on a US keyboard).

Hiding it does not stop what is running inside. **Quitting OmniSpaceWM or turning this terminal off closes every tab of the built-in one, also when it is hidden.** Save your work in it first.

**Turn it on or off:** **Settings > Quake Terminal > Enable Quake Terminal**. It is on by default.

## Choose a Terminal

| **Terminal** setting | What you need |
| --- | --- |
| **Ghostty** (default) | Nothing. It is built into OmniSpaceWM |
| **Kitty** | The Kitty app, installed separately |
| **foot** | foot for macOS, installed separately. It has no tabs or splits |

The rest of this page describes the built-in one.

## Inside the Terminal

A tab is a separate terminal session. A pane is part of a tab that you have split.

**Closing a tab or pane stops whatever is running in it, and by default OmniSpaceWM does not ask first.** To put the terminal away, press Option + Backtick instead.

| Action | Shortcut |
| --- | --- |
| New tab | Command + T |
| Close tab | Command + W |
| Next, previous tab | Control + Tab, Control + Shift + Tab |
| Go to tab 1 to 9 | Command + 1 to 9 |
| Split side by side | Command + D |
| Split top and bottom | Command + Shift + D |
| Move between panes | Command + Option + arrow keys |
| Make panes equal | Command + Shift + Equals |
| Close pane | Command + Shift + W |

If you use the Ghostty app, the Quake terminal reads the same configuration files, so your fonts, colors and shortcuts carry over. Those files can also change the shortcuts above.

## Move and Resize It

- Drag an edge to resize it.
- Hold Command + Option and drag to move it.
- To undo that, use **Reset to Default Position** in Settings. The button appears once you have moved or resized it.

## Quake Terminal Settings

| Setting | What it does | Default |
| --- | --- | --- |
| **Position** | Top, bottom, left, right or center | Center |
| **Show On** | Which display it appears on: the one with the mouse, the one with the focused window, or the main one | Focused Window's Monitor |
| **Width**, **Height** | Size as a share of the display | 50% each |
| **Quake Background Opacity** | Lower values let you see through it | 100% |
| **Background Effect** | Blur or glass. You only see it when opacity is below 100% | Standard Blur |
| **Animation Duration** | How long it takes to appear | 0.2 seconds |
| **Auto-hide on Focus Loss** | Hides it when you click elsewhere | Off |

A program in the terminal may ask to read or replace your clipboard, or you may paste text that could run commands. OmniSpaceWM can show a warning with **Deny** and **Allow**. Choose **Deny** if you did not expect it.

**Permission:** none beyond the ones OmniSpaceWM already has. macOS may ask when a command you run touches protected folders.

---

**Next:** [Menu Anywhere](menu-anywhere.md) · **Related:** [The Tools at a Glance](tools.md), [App Theming](app-theming.md) · [All pages](README.md)
