# OmniSpaceWM

> [!WARNING]
> **This is an experimental personal project. Do not rely on it.** OmniSpaceWM is an unofficial remix of OmniWM, an app that arranges Mac windows in tiles.
>
> - It moves and resizes the windows of your other applications, and can lose track of them.
> - It uses private macOS features, which can stop working with any macOS update.
> - It has been tested on one Mac only, and the app has never been used live.
> - It comes without support or warranty.

OmniSpaceWM is for people who often change displays. It is based on [OmniWM](https://github.com/OmniNull/OmniWM), with ideas from [Spaceman](https://github.com/anomalyco/spaceman) and [omacosy](https://github.com/paulsp94/omacosy). None of these projects supports it: do not report its problems there. For everyday use, get the official OmniWM.

**Lost a window?** Use the [rescue command](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/docs/gather-windows.md). It works without the app.

## What Has Been Tested

As of December 26, 2026:

| Part | State |
| --- | --- |
| `gather-windows` brings lost windows back | Finished. Tried with real windows on one Mac with four displays |
| `parktest` tries hiding windows on a display that exists only in software | Finished as a trial, on the same Mac. Not for daily use |
| The app: a workspace (a group of windows) can belong to the fourth to eighth display | Automated tests only, in which two of OmniWM's own tests fail on this Mac. **Never run live** |
| `osrec`, a layout recorder, and `init.luau`, a script for the app | Passed their own tests. **Never used with the running app** |

[Tested Configurations](https://github.com/tgoeke/OmniSpaceWM/blob/docs/tested-configurations.md) has the results.

**Planned, not built:** a signed `gather-windows` download, and in the app: pausing tiling, pinned windows, a Game Mode and a parking display.

## Build the App

There are no downloads. You need an Apple silicon Mac with macOS 27, where **Displays have separate Spaces** [is on](https://github.com/tgoeke/OmniSpaceWM/blob/docs/guide/first-launch.md#before-you-start).

1. Run `git clone https://github.com/tgoeke/OmniSpaceWM.git && cd OmniSpaceWM`. Stay on `main`.
2. Do step 1 of [CONTRIBUTING.md](CONTRIBUTING.md). Of its step 2, run only `swiftly install` and `swift --version`: the rest gets the original app.
3. Save your work, quit OmniWM if you use it, and do steps 3 to 5, including the first-launch permissions. `make run` opens OmniSpaceWM, which rearranges your windows. Skip step 6.
4. Use the new display ranks only in `~/.config/omnispacewm/settings.luau`. Official OmniWM releases reject a file with them.

## Branches

| Branch | What It Holds |
| --- | --- |
| `main` | The app |
| [`dev`](https://github.com/tgoeke/OmniSpaceWM/tree/dev) | App changes being built and tested |
| [`orig`](https://github.com/tgoeke/OmniSpaceWM/tree/orig) | The untouched original, with its [README and credits](https://github.com/tgoeke/OmniSpaceWM/blob/orig/README.md) |
| [`docs`](https://github.com/tgoeke/OmniSpaceWM/tree/docs) | Documents, with a [user guide](https://github.com/tgoeke/OmniSpaceWM/blob/docs/guide/README.md) |
| [`ospark`](https://github.com/tgoeke/OmniSpaceWM/tree/ospark) | `gather-windows`, `parktest` |
| [`osrec`](https://github.com/tgoeke/OmniSpaceWM/tree/osrec) | The recorder |
| [`config`](https://github.com/tgoeke/OmniSpaceWM/tree/config) | `init.luau` |

## License

The app (`main`, `dev`, `orig`) is [GPL-2.0-only](LICENSE). Copyright (C) 2026 OmniNull. The other branches are MIT, except a short native fullscreen example in `init.luau`, which follows OmniWM's GPL-2.0-only documentation.
