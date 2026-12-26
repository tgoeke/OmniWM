# Where Files Are

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

`~` means your home folder. Folders that start with a dot are hidden. In Finder, press Command + Shift + G and paste a path. Some of these folders appear only when they are first needed.

Settings and state are in separate folders. **State** is what OmniSpaceWM remembers for itself, such as where windows were.

| Path | What it holds | Edit it? |
| --- | --- | --- |
| `~/Applications/OmniSpaceWM.app` | The app, with `osctl` inside | No |
| `~/.config/omnispacewm/settings.luau` | Your settings | Yes, or use Settings |
| `~/.config/omnispacewm/init.luau` | Your script, if you added one | Yes |
| `~/.config/omnispacewm/omniwm-config.d.luau` | Help for code editors. OmniSpaceWM rewrites it. The name comes from OmniWM | No |
| `~/.config/omnispacewm/shell/shell.luau` | Your style, palette and bar choices | Usually through Settings |
| `~/.config/omnispacewm/shell/default/` | The built-in style | No |
| `~/.config/omnispacewm/shell/.backups/` | Old copies of styles that you replaced or removed | Only to recover one |
| `~/.config/omnispacewm/flex/` and `apps/` | Add-on scripts and OmniSpaceWM's own small apps, if you install any | Rarely |
| `~/.local/state/omnispacewm/` | Remembered window positions, clipboard history if it is on, values saved by scripts, and app theming backups | No |
| `~/.local/state/omnispacewm/diagnostics/` | Recordings from Troubleshooting | You may delete old ones |
| `~/Library/Application Support/works.summitcode.omnispacewm/` | The IPC connection | No |
| `~/Library/Application Support/com.barut.OmniWM/external-claims/` | External Claims files, if you turned that on. The official OmniWM uses the same folder | No |
| `~/.local/bin/osrec` | The [layout recorder](osrec.md), if you installed it | No |
| `~/Library/Logs/omnispacewm/osrec/` | The recorder's journal | No |
| `~/.config/omnispacewm/ospark.json` | Settings of the separate [window tools](missing-window.md#rescue-windows-without-omnispacewm), if you made this file | Yes |
| `~/Library/Logs/omnispacewm/ospark/` | Logs of the window tools | You may delete old ones |
| `~/Library/Application Support/omnispacewm/ospark/` | Window positions that the tool `parktest` saved | No |
| The `OmniSpaceWM` folder that you cloned | The source of the app. The app does not need it to run | Only to change the app |

The state folder and the diagnostics recordings can contain window titles and clipboard text. `settings.luau` can hold a window title too, if an [app rule](app-rules.md) matches one. Do not send them to anyone without checking.

The official OmniWM uses `omniwm` instead of `omnispacewm`, so its settings are separate. Do not run both apps at once, because both would move the same windows. OmniSpaceWM does not start while OmniWM is running, but it does not notice an OmniWM that you open later.

## Custom Folders and Links

Skip this if you never set these variables or made links.

- **`XDG_CONFIG_HOME` or `XDG_STATE_HOME`,** set to an absolute path, takes the place of `~/.config` or `~/.local/state`. The window tools do not use it: their `ospark.json` is always in `~/.config/omnispacewm`, so back it up separately.
- **`OMNIWM_SOCKET`** moves the IPC connection and its `.secret` file. OmniSpaceWM adds `.omnispacewm` to the path that you set. The recorder `osrec` ignores this variable, so it cannot reach the app then. External Claims stays in Application Support.
- **Before you quit,** see which settings folder the app uses with **Settings > Advanced > Reveal Settings File**. Use your folders in place of the ones in this guide.
- **To open the app with the same variables,** set them and run `make use-dev` in your `OmniSpaceWM` folder.
- **If a file or folder is a link,** a copy of it is only another link. Back up what it points to as well. To replace it, rename the link and put the new file beside it.

---

**Next:** [Back Up and Restore](backup.md) · **Related:** [Record a Problem](record-a-problem.md), [Remove Everything](remove.md) · [All pages](README.md)
