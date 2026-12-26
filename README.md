# ospark

> [!WARNING]
> **This is an experimental personal project. Do not rely on it.** Its small tools bring back Mac windows that are out of reach.
>
> - It moves the windows of your other applications. Save your work first.
> - It uses private macOS features, which can stop working with any macOS update.
> - It has been tested on one Mac only.
> - It comes without support or warranty.

| Tool | What It Does | More |
| --- | --- | --- |
| `gather-windows` | Brings lost windows back to the main display | [Rescue command](docs/gather-windows.md) |
| `parktest` | Tries hiding windows on a display that exists only in software. A trial, not for daily use | [Parking test](docs/parktest.md) |
| `ospark-check` | Measures what the other two really do, with test windows | [Testing](docs/testing.md) |

The tools work without OmniSpaceWM, the [unofficial remix](https://github.com/tgoeke/OmniSpaceWM) of OmniWM that they belong to. [Tested Configurations](https://github.com/tgoeke/OmniSpaceWM/blob/docs/tested-configurations.md) says what was tried, and on which Mac and displays.

## Bring Lost Windows Back

**Did it disappear during or after a `parktest` run?**

1. If the test still runs, press Ctrl-C once in its terminal and wait until it ends.
2. If the window is still missing, run `parktest restore`, which returns the test's windows to their places.
3. Only if a window is out of reach after that, run `gather-windows`. [Details](docs/parktest.md#if-a-window-is-missing-after-a-test).

**For any other lost window,** [install the tools](#install), save your work and quit OmniSpaceWM or OmniWM. Then look at what would move:

```sh
gather-windows --dry-run
```

This counts windows and moves nothing. Then move those out of reach. **There is no undo, and a window that is too large gets smaller:**

```sh
gather-windows
```

Do not touch the windows until it ends, usually within about eight seconds. It checks only the desktops (Spaces) that your displays show now, and skips minimized and fullscreen windows. [Rescue command](docs/gather-windows.md) has every option, limit and exit status.

## Install

Is an earlier version installed? Then follow [Update](#update).

You need an Apple silicon Mac with macOS 27, and Xcode 27.3. There is no ready-made download. These commands get the source, build it and copy two commands to `~/.local/bin`.

```sh
git clone --branch ospark --single-branch https://github.com/tgoeke/OmniSpaceWM.git ospark
cd ospark
xcrun swift build -c release
mkdir -p ~/.local/bin
cp .build/release/gather-windows .build/release/parktest ~/.local/bin/
```

If Terminal says `command not found`, type `~/.local/bin/gather-windows` or `~/.local/bin/parktest`. Keep both in the same folder. Nothing starts at login or stays running.

Your terminal needs a [permission](docs/gather-windows.md#the-permission) to control other applications. Without it, `gather-windows` says where to allow it.

## Try the Parking Display

First read [Before You Start](docs/parktest.md#before-you-start). macOS can move **any** window that is not wholly on one display, and `parktest` returns only those that it chose for the test.

```sh
parktest plan
parktest own
```

`plan` says where the parking display would go, and changes nothing. `own` hides test windows for 20 seconds, and hides none of yours. To stop, press Ctrl-C once and wait until it ends.

If something looked wrong, `parktest log` prints the [log](docs/parktest-logs.md) of the last run of either command. Logs never contain window titles, and stay on your Mac. If a wait is too short for your Mac, change it in the [settings](docs/settings.md).

## Update

1. If a `parktest` is running, wait until it ends. A version from before December 26, 2026 keeps its positions in another folder: run its own `parktest restore` before you replace it. Then look in `~/Library/Application Support/omnispacewm/ospark` for files whose names begin with `parktest-positions`:
   - **None:** go on.
   - **Any:** first copy all of them to another folder, because an older version can replace one. Then run `parktest restore; echo $?` with the version that you have, because a later one cannot always use the file. Check your windows. If the last line is not `0` or a window is not back, see [When `parktest restore` Cannot Return a Window](docs/parktest-restore.md).
2. In the `ospark` folder that you cloned, run `git pull`. Then run the last three commands of [Install](#install).

## Remove

1. Do step 1 of [Update](#update), even if no test was killed.
2. Remove the commands:

   ```sh
   rm ~/.local/bin/gather-windows ~/.local/bin/parktest
   ```

   Then [take your terminal's permission back](INSTALL.md#take-the-permission-back).

3. If you like, delete your settings file `~/.config/omnispacewm/ospark.json` and the folder `~/Library/Logs/omnispacewm/ospark`. Delete `~/Library/Application Support/omnispacewm/ospark` only when all windows are back or its files are kept elsewhere. Keep the `omnispacewm` folders: other programs use them too.

## Work on It

`make check` builds everything and runs every test that needs no window. GitHub does the same after every push to `ospark`, and only a Mac with real displays can do the [live checks](docs/testing.md#what-github-checks). [Testing](docs/testing.md) explains all of it. [Releasing](docs/releasing.md) says how a signed version is made.

## License

MIT. See [LICENSE](LICENSE).
