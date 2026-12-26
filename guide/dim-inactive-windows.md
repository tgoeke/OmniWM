# Dim Inactive Windows

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

This darkens or lightens every managed window except the one you are using, so the active one stands out. It is off by default.

**Turn it on or off**, in any of these ways:

- Click the **Dim Inactive** tile in the status menu.
- Use **Settings > Appearance > Window Borders > Dim Inactive Windows**.
- Run **Toggle Dim Inactive Windows** from the command palette. It has no default shortcut.

These settings appear once it is on:

| Setting | What it does | Default |
| --- | --- | --- |
| **Dim Toward** | **Dark** or **Light** | Dark |
| **Strength** | How strong the effect is, 0% to 100% | 5% |
| One switch per display | Turn this off to keep the windows on that display at full brightness | On |

The default is subtle. If you cannot see a change, raise **Strength**.

Dimming pauses while Overview is open, or when the active app is one OmniSpaceWM does not manage. If OmniSpaceWM quits unexpectedly and leaves windows dimmed, opening it again restores them.

To keep one app bright, add an app rule with **Keep Matching Windows Bright**. See [App Rules](app-rules.md).

**Permission:** none.

---

**Next:** [App Theming](app-theming.md) · **Related:** [App Rules](app-rules.md), [Styles and Colors](styles-and-colors.md) · [All pages](README.md)
