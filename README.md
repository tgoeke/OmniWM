# omnipark

> [!WARNING]
> **This is an experimental personal project. Do not rely on it.**
>
> - It moves the windows of your other applications. Save your work first.
> - It uses private macOS features, which can stop working with any macOS update.
> - It has been tested on one Mac only.
> - It comes without support or warranty.

Small command-line tools for windows that are out of reach. They work without OmniWM, and belong to an [unofficial remix](https://github.com/tgoeke/OmniWM) of it.

| Tool | What It Does | More |
| --- | --- | --- |
| `gather-windows` | Brings lost windows back to the main display | [Rescue command](docs/gather-windows.md) |
| `parktest` | Tries hiding windows on a display that exists only in software. A trial, not for daily use | [Parking test](docs/parktest.md) |
| `omnipark-check` | Measures what the other two really do, with test windows | [Testing](docs/testing.md) |

What was tried, and on which Mac and displays, is in [Tested Configurations](https://github.com/tgoeke/OmniWM/blob/omni-docs/tested-configurations.md).

## Install

You need an Apple silicon Mac with macOS 27, and Xcode 27.3. There is no download yet. Building downloads and installs nothing.

```sh
git clone --branch omnipark --single-branch https://github.com/tgoeke/OmniWM.git omnipark
cd omnipark
xcrun swift build -c release
mkdir -p ~/.local/bin
cp .build/release/gather-windows .build/release/parktest ~/.local/bin/
```

`~/.local/bin` must be in your `PATH`. Keep both commands in the same folder, because `parktest` needs `gather-windows` beside it. To update, run `git pull`, then build and copy again. Nothing starts at login or stays running.

Your terminal needs the Accessibility permission. Without it, `gather-windows` says which application to turn on in System Settings > Privacy & Security > Accessibility.

## Bring Lost Windows Back

```sh
gather-windows --dry-run   # Says what would move, and moves nothing.
gather-windows             # Moves the windows that are out of reach.
```

Do not touch the windows until it ends, after about eight seconds at most. It checks only the Spaces in view, and leaves minimized and fullscreen windows alone. [Rescue command](docs/gather-windows.md) has every option, limit and exit status.

## Try the Parking Display

Read [Before You Start](docs/parktest.md#before-you-start) first.

```sh
parktest plan      # Says where the parking display would go, and changes nothing.
parktest own       # Hides test windows for 20 seconds, and no window of yours.
parktest restore   # Returns your windows after a crash.
```

To stop a test, press Ctrl-C once and wait. Your windows return first.

## If Something Goes Wrong

- **A window is missing after `parktest`:** run `parktest restore`, then `gather-windows`. See [After a Crash](docs/parktest.md#after-a-crash).
- **Something looked wrong:** run `parktest log`. It prints the [log](docs/parktest.md#logs) of the last run of either command. Logs never contain window titles, and stay on your Mac.
- **A wait is too short for your Mac:** change it in the [settings](docs/settings.md).

## Remove

1. Run `parktest restore`, even if no test was killed: a test that ended normally can also have left a window that did not return. Go on only when the exit status is `0`. While windows are still saved, `parktest` is the only command that can return them.
2. Remove the commands:

   ```sh
   rm ~/.local/bin/gather-windows ~/.local/bin/parktest
   ```

3. Delete what they left behind, if you like: your settings in `~/.config/omnipark`, the folder `~/Library/Application Support/omnipark`, and the logs in `~/Library/Logs/omnipark`.

You can delete the logs at any time. Before step 1 has ended with `0`, do not delete `parktest-positions.json` in the `Application Support` folder: it is the only record of where your windows were.

## Work on It

`make check` builds everything and runs every test that needs no window. [Testing](docs/testing.md) explains it, the live checks and how the code is divided.

## License

MIT. See [LICENSE](LICENSE).
