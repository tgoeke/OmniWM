# OmniWM Remix

> [!WARNING]
> **This is an experimental personal project. Do not rely on it.**
>
> - It moves and resizes the windows of your other applications, and it can lose track of them.
> - It uses private macOS features, which can stop working with any macOS update.
> - It has been tested on one Mac only, and the changed app has never been used live.
> - It comes without support or warranty.

A personal remix of [OmniWM](https://github.com/OmniNull/OmniWM), the tiling window manager for Mac, with ideas from [Spaceman](https://github.com/anomalyco/spaceman) and [omacosy](https://github.com/paulsp94/omacosy). It is meant for using several displays and changing them often.

**This is not the official OmniWM.** None of those projects supports it, so please do not report its problems to them. For an app to use every day, get the [official OmniWM](https://github.com/OmniNull/OmniWM).

## What Works Today

As of December 25, 2026:

| Part | State |
| --- | --- |
| `gather-windows` brings lost windows back to the main display | Finished. Tried with real windows on one Mac with four displays |
| `parktest` tries hiding windows on a display that exists only in software | Finished as a trial, on the same Mac. Not for daily use |
| The app: a workspace can belong to the fourth to eighth display | Passed the automated tests. **Never run live** |
| A layout recorder, `omnirec`, and a script for the app | Passed their own tests. **Never used with a running OmniWM** |

The first two work without OmniWM. [Tested Configurations](https://github.com/tgoeke/OmniWM/blob/omni-docs/tested-configurations.md) has the results.

**Planned, not built:** a signed download of `gather-windows`, the new name OmniSpaceWM, pausing tiling, pinned windows, a Game Mode and a parking display.

## Try It

There are no downloads yet. You build each part yourself on an Apple silicon Mac with macOS 27.

- **`gather-windows`:** start with the [`omnipark` branch](https://github.com/tgoeke/OmniWM/tree/omnipark).
- **The app:** clone this repository, and follow [CONTRIBUTING.md](CONTRIBUTING.md) without its `upstream` steps, which switch to the original app. Keep a separate copy of your settings: OmniWM 0.9.6 rejects a settings file that uses the new display ranks.

The [user guide](https://github.com/tgoeke/OmniWM/blob/omni-docs/user-guide.md) is written for newcomers. It has not been checked against the running app.

## Branches

| Branch | What It Holds |
| --- | --- |
| `main` | The remix |
| [`omni-dev`](https://github.com/tgoeke/OmniWM/tree/omni-dev) | Changes to the app that are being built and tested |
| [`orig`](https://github.com/tgoeke/OmniWM/tree/orig) | The original OmniWM, untouched, with its [README and credits](https://github.com/tgoeke/OmniWM/blob/orig/README.md) |
| [`omni-docs`](https://github.com/tgoeke/OmniWM/tree/omni-docs) | The documents |
| [`omnipark`](https://github.com/tgoeke/OmniWM/tree/omnipark) | `gather-windows` and `parktest` |
| [`omnirec`](https://github.com/tgoeke/OmniWM/tree/omnirec) | The layout recorder |
| [`omniwm-config`](https://github.com/tgoeke/OmniWM/tree/omniwm-config) | The script for the app |

## License

The app on `main`, `omni-dev` and `orig` is [GPL-2.0-only](LICENSE). The other branches are MIT, except a short native fullscreen example in `init.luau` on `omniwm-config`, which follows OmniWM's GPL-2.0-only documentation.
