# OmniWM Remix

> [!WARNING]
> **This is an experimental personal project. Do not rely on it.** It is an unofficial version of OmniWM, an app that arranges Mac windows in tiles.
>
> - It moves and resizes the windows of your other applications, and can lose track of them.
> - It uses private macOS features, which can stop working with any macOS update.
> - It has been tested on one Mac only, and the changed app has never been used live.
> - It comes without support or warranty.

The remix is for people who often change displays. It adds ideas from [Spaceman](https://github.com/anomalyco/spaceman) and [omacosy](https://github.com/paulsp94/omacosy) to [OmniWM](https://github.com/OmniNull/OmniWM). None of these projects supports it: do not report its problems to them. For everyday use, get the official OmniWM.

**Lost a window?** Use the [rescue command](https://github.com/tgoeke/OmniWM/blob/omnipark/docs/gather-windows.md). It works without OmniWM.

## What Has Been Tested

As of December 25, 2026:

| Part | State |
| --- | --- |
| `gather-windows` brings lost windows back | Finished. Tried with real windows on one Mac with four displays |
| `parktest` tries hiding windows on a display that exists only in software | Finished as a trial, on the same Mac. Not for daily use |
| The app: a workspace (a group of windows) can belong to the fourth to eighth display | Passed the automated tests. **Never run live** |
| `omnirec`, a layout recorder, and `init.luau`, a script for the app | Passed their own tests. **Never used with a running OmniWM** |

[Tested Configurations](https://github.com/tgoeke/OmniWM/blob/omni-docs/tested-configurations.md) has the results.

**Planned, not built:** a signed download of `gather-windows`, the new name OmniSpaceWM, and in the app: pausing tiling, pinned windows, a Game Mode and a parking display.

## Build the App

There are no downloads. You need an Apple silicon Mac with macOS 27, where **Displays have separate Spaces** [is on](https://github.com/tgoeke/OmniWM/blob/omni-docs/guide/first-launch.md#before-you-start).

1. Run `git clone https://github.com/tgoeke/OmniWM.git OmniWM-remix && cd OmniWM-remix`. Stay on `main`.
2. Do step 1 of [CONTRIBUTING.md](CONTRIBUTING.md). Of its step 2, run only `swiftly install` and `swift --version`: the rest gets the original app.
3. Save your work, and do steps 3 to 5, including the first-launch permissions. `make run` quits a running OmniWM and opens the remix, which rearranges your windows. Skip step 6.
4. Use the new display ranks only in `~/.config/omnispacewm/settings.luau` (or an absolute `$XDG_CONFIG_HOME`). Official OmniWM releases reject a file with them.

## Branches

| Branch | What It Holds |
| --- | --- |
| `main` | The remix |
| [`omni-dev`](https://github.com/tgoeke/OmniWM/tree/omni-dev) | App changes being built and tested |
| [`orig`](https://github.com/tgoeke/OmniWM/tree/orig) | The untouched original, with its [README and credits](https://github.com/tgoeke/OmniWM/blob/orig/README.md) |
| [`omni-docs`](https://github.com/tgoeke/OmniWM/tree/omni-docs) | Documents, with a [user guide](https://github.com/tgoeke/OmniWM/blob/omni-docs/guide/README.md) |
| [`omnipark`](https://github.com/tgoeke/OmniWM/tree/omnipark) | `gather-windows`, `parktest` |
| [`omnirec`](https://github.com/tgoeke/OmniWM/tree/omnirec) | The recorder |
| [`omniwm-config`](https://github.com/tgoeke/OmniWM/tree/omniwm-config) | `init.luau` |

## License

The app (`main`, `omni-dev`, `orig`) is [GPL-2.0-only](LICENSE). Copyright (C) 2026 OmniNull. The other branches are MIT, except a short native fullscreen example in `init.luau`, which follows OmniWM's GPL-2.0-only documentation.
