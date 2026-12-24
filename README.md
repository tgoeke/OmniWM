# OmniWM configuration

`init.luau` is the script for OmniWM Dev: app groups, native fullscreen return and the recorder hotkey. It does not decide
where any app, window or workspace goes. `settings.luau` is not kept here, because OmniWM writes it; the changes to make in
it are listed below.

| Shortcut | Action |
| --- | --- |
| `Control + Option + Shift + W` | Record a layout problem with `omnirec mark` |

No default OmniWM shortcut uses this chord. Magnet and Raycast were not checked; look there if it does nothing. There are
no app groups yet. Each one you add appears in the command palette as **Open Group: Name**, with a chord if you give it one.

## Deploy

OmniWM Dev uses `~/.config/omniwm-dev`. Launch the app once first, so that the folder exists.

```sh
target=~/.config/omniwm-dev
backup="$target.backup-$(date +%Y%m%d-%H%M%S)"
cp -Rp "$target" "$backup"
if [ -e "$target/init.luau" ]; then
    echo "init.luau already exists and was not changed. Differences, if any:"
    diff "$target/init.luau" ~/current/omni/omniwm-config/init.luau
else
    cp ~/current/omni/omniwm-config/init.luau "$target/init.luau"
fi
```

If the file already exists, copy anything it has that ours lacks, such as your own groups, into the project's `init.luau`.
Only then replace it. Updating the script later works the same way:

```sh
cp ~/current/omni/omniwm-config/init.luau ~/.config/omniwm-dev/init.luau
```

OmniWM reloads the file when it is saved. If it does not load, a notice gives the line and the last working script keeps
running. Nothing should appear under **Issues Detected** in the status menu.

Before copying an edited file, run the checks:

```sh
~/current/omni/omniwm-config/tests/run.sh
```

This type-checks against the definitions in the `wp6-display-ranks` branch and runs the behavior tests with a stub of the
OmniWM API, in the Luau VM that OmniWM vendors. It needs `make setup-tools` in `OmniWM/` and a C++ compiler. The tests use
their own group, so adding groups does not require changing them.

## Add an app group

A group is a list of apps that open together on the workspace you are using. The list, `groups`, is in section 1 at the top
of `init.luau` and starts empty. To add one, put a block like this between its braces:

```lua
{
    name = "Example",
    chord = "Control+Option+Shift+E",
    apps = {
        { name = "TextEdit", bundleId = "com.apple.TextEdit" },
        { name = "Calculator", bundleId = "com.apple.calculator" },
    },
},
```

- **`name`** appears in the palette and in notices.
- **`chord`** is optional. Without it, open the group from the command palette.
- **`apps`** open in this order. Find a bundle ID with
  `defaults read "/Applications/Name.app/Contents/Info" CFBundleIdentifier`, and copy it exactly, including capitals.
- **Timing:** `DEADLINE_SECONDS`, `LAUNCH_SECONDS` and `SETTLE_SECONDS` in section 2.

### How opening a group behaves

- Apps with any managed window are left alone, wherever the window is, including minimized and native fullscreen windows.
- Missing apps open one at a time, without coming to the front. One that fails is named in a notice, and the rest still
  open. If a launch does not report back within `LAUNCH_SECONDS`, the next app opens anyway. OmniWM refuses launches while
  Overview is open.
- A second press opens nothing while an app from the group has no window yet, even if OmniWM refused its launch, because the
  script cannot tell a refused launch from a slow one. You can try again when the wait ends (`DEADLINE_SECONDS` after the
  last launch) and a notice names the missing apps.
- If OmniWM's window list is incomplete (more than 256 windows, or 128 KiB), nothing opens.

### If you switch workspace while a group opens

OmniWM puts a new window on the workspace in use when the window appears, or back where it was if the app was quit less
than two minutes ago. The script sends such windows to the workspace where you started the group. You stay where you are.

- A window moves about two seconds after the last group window opened (`SETTLE_SECONDS`), so that the app can finish taking
  focus first. If the new window had focus, focus returns to another window on your workspace.
- Only windows from the launch move. Once an app has a tiled window and that quiet time has passed, its later windows are
  yours. A floating window may be a splash screen, so the script keeps watching for the main one. An app that only opens
  floating windows, such as Calculator, is watched until the deadline.
- A window you have already moved or closed, or that is in native fullscreen, is left alone.
- If OmniWM refuses a move, for example while Overview is open, it shows a notice and the script tries again until the
  deadline.
- `DEADLINE_SECONDS` after the last launch, the script gives up. An app that opens later than that opens where you are.

Keep `focus.followsWindowToMonitor` at its default, `false`. If it is on, OmniWM follows a focused window that moves, which
would take you back to the group. An app that takes focus again after its window has moved can also take you there.

## Settings for OmniWM Dev

**The `rank` form below needs the WP6 build.** Release 0.9.6, and the fork before WP6, reject the whole file if it contains
`type = "rank"`. Never copy these settings to a release install.

Edit the `settings.luau` that OmniWM generated. Do not replace the file with these fragments: a list you supply replaces
the whole default list, and one unknown key or bad value rejects the whole file. Keep all nine workspace rows, their `id`
values and the default `appRules`. Complete the Welcome setup and the Monitor Setup assistant first. Their choices for layout,
shortcuts, bar, animations and display routing are yours, so nothing here overwrites them.

Set these existing values:

| Setting | Value |
| --- | --- |
| `general.ipcEnabled` | `true` |
| `general.restoreReopenedAppWindows` | `true` |

Two more are worth trying, and are off by default: `focus.crossesMonitorAtEdge` and `focus.moveCrossesMonitorAtEdge`. With
them on, focus or a moved window continues to the next display at a screen edge.

### Give every display a workspace

Every connected display needs at least one workspace. Monitor Setup makes sure of this for the displays connected when you
run it; the steps below do the same by hand. Beyond that, nothing here says which workspace belongs where. The
default settings give workspaces only to the main and secondary displays, so a third or later display needs one from you.

In `workspaces`, change `monitorAssignment` in a row of your choice:

```lua
monitorAssignment = { type = "tertiary" },          -- the third display
monitorAssignment = { type = "rank", rank = 4 },    -- the fourth display; ranks go up to 8
```

- Ranks 1 to 3 are `main`, `secondary` and `tertiary`. The `rank` form accepts only 4 to 8.
- Ranks count connected displays and close up: when one disconnects, the displays after it move up. If fewer displays are
  connected than a workspace's rank, the workspace uses a connected display and stays reachable.
- Without a ranking, the macOS main display is first and the rest follow their positions in the arrangement. To choose the
  order, list displays in `monitors.ranking`. Disconnected entries are skipped, so one list can serve desk and travel.

  ```lua
  monitors = {
      ranking = {
          { name = "FIRST-DISPLAY-NAME" },
          { name = "SECOND-DISPLAY-NAME" },
      },
  },
  ```

  Use the names OmniWM reports. Two displays with the same name each need a `displayUUID` as well.

  ```sh
  "$HOME/Applications/OmniWM Dev.app/Contents/MacOS/omniwmctl" query displays    # needs IPC on
  ```

- To have more than nine workspaces, add a row with a new UUID as `id` (`uuidgen` prints one) and the next number as
  `name`. Keep that `id` from then on. Default shortcuts cover 1 to 9, so set the new ones in
  **Settings > Keyboard Shortcuts**.

The `rank` form matches the WP6 branch `wp6-display-ranks`. It has not been tried in a running Dev build yet.

## Roll back

- **Script only:** delete `init.luau` from the config folder, or copy the previous one back. OmniWM drops its
  shortcuts at once. Windows stay where they are.
- **Everything:** quit OmniWM, move the config folder aside, and move the backup folder to its place.

## Not verified on the host

Nothing here has run in the live app: real app launches, whether every app opens a window when launched in the background,
focus while windows move between workspaces, the recorder hotkey with a real `omnirec`, and conflicts with other shortcut
tools.

## License

MIT. See `LICENSE`. One part is not covered by it: the handler in `init.luau` that returns to a native fullscreen window
follows an example in OmniWM's documentation, which is GPL-2.0-only.
