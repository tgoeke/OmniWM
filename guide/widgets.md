# Widgets and Panels

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

A **widget** is one item on the bar, such as the clock. Many widgets open a panel when you click them. The part of OmniSpaceWM that draws the bar, its panels and other on-screen extras is called **OmniShell**.

You change all of this in **Settings > Styles & Widgets**, which has three tabs: **Bar**, **Island** and **Drawers**.

## Add, Move and Remove Widgets

- **Add:** in the **Bar** tab, choose **Add Widget…**, then **Add to** and a side.
- **Move:** drag widgets in the list.
- **Change:** select a widget to see its options.
- **Remove:** select it and choose **Remove from Bar**.
- **Start over:** **Use Style Layout…** restores the original layout and keeps your widget options.

You can also add a running app's menu bar icon. It appears under **Menu Bar Apps** in the same list.

## Panels on the Default Bar

| Item | What its panel does | Extra permission |
| --- | --- | --- |
| Now playing | Playback controls and lyrics. Right-click plays or pauses | None |
| Volume | Volume, sound output and per-app volume. Scroll over it to change the volume | System Audio Recording, for per-app volume only |
| Wi-Fi | Connection details | Location, to show the network name |
| Battery | Charge and power details | None |
| Control Center | Audio, displays, media, calendar, weather and system pages. This is OmniSpaceWM's own, not Apple's | Calendar and Bluetooth, for those parts |
| System stats | Processor, memory, graphics, disk and network use | None |
| Clock | Calendar and upcoming events | Calendar, for events |

The **Toggle System Stats** command opens the stats panel too. It has no default shortcut.

## Weather and Lyrics Use the Internet

Both are allowed by default. Turn either off in **Settings > Network & Permissions**, under **Built-in Services**.

| Service | What is sent | Where |
| --- | --- | --- |
| Weather | The city or coordinates you set | open-meteo.com |
| Lyrics | The title, artist, album and length of the playing track | lrclib.net |

The same page lists what any installed widget may contact, and lets you allow, deny or reset it.

## Dynamic Island

The Dynamic Island is an optional floating panel that shows the current workspace and window. Click it to expand it. It is off by default. Turn it on with **Show Dynamic Island** in the **Island** tab. It works with or without the workspace bar.

## Drawers

A drawer is a panel that slides out from a screen edge and holds the panels of several widgets. The default style has none. Create one in the **Drawers** tab, choose its edge and widgets, and use **Configure Shortcut…** to give it a key.

---

**Next:** [Styles and Colors](styles-and-colors.md) · **Related:** [Workspace Bar](workspace-bar.md), [Notifications](notifications.md) · [All pages](README.md)
