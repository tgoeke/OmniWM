# OmniWM configuration

`init.luau` is the script for the desk workflow: window rules, app groups, native fullscreen return and the recorder
hotkey. It is the same file for release 0.9.6 and OmniWM Dev. `settings.luau` is not kept here, because OmniWM writes
it; the changes to make in it are listed below.

| Shortcut | Action |
| --- | --- |
| `Control + Option + Shift + D` | Open the Desk group: Warp, VS Code, Chrome, Proton Mail, ending on workspace 1 |
| `Control + Option + Shift + W` | Record a layout problem with `omnirec mark` |

Neither chord is used by a default OmniWM shortcut in 0.9.6 or the fork. Magnet and Raycast were not checked; look
there if a chord does nothing. The group is also in the command palette as **Open Group: Desk**.

## Deploy

Use `omniwm` for the release and `omniwm-dev` for Dev. Launch the app once first, so that the folder exists.

```sh
target=~/.config/omniwm            # or ~/.config/omniwm-dev
backup="$target.backup-$(date +%Y%m%d-%H%M%S)"
cp -Rp "$target" "$backup"
ls "$target/init.luau"             # if this exists and is not ours, merge by hand instead of copying
cp ~/current/omni/omniwm-config/init.luau "$target/init.luau"
```

OmniWM reloads the file when it is saved. If it does not load, a notice gives the line and the last working script keeps
running. Nothing should appear under **Issues Detected** in the status menu.

Before copying an edited file, run the checks:

```sh
~/current/omni/omniwm-config/tests/run.sh
```

This type-checks against both versions and runs the behavior tests with a stub of the OmniWM API, in the Luau VM that
OmniWM vendors. It needs `make setup-tools` in `OmniWM/` and a C++ compiler. Some tests name the current apps, so
changing assignments can require updating them.

## Edit rules and groups

Everything to edit is in sections 1 to 3 at the top of `init.luau`.

- **Move an app:** change its `workspace` in the applications table. Groups pick up the change.
- **Add an app:** add a row. Find the bundle ID with
  `defaults read "/Applications/Name.app/Contents/Info" CFBundleIdentifier`. Two rows with one bundle ID fail the load.
- **Remove a rule:** delete the row, and the name from any group. If **Show in Finder** keeps pulling you to workspace 5,
  delete the Finder row.
- **Starting width:** `span` applies to every new window of that app, not only the first. Warp uses one third.
- **Add a group:** copy the Desk block. `apps` holds names from the applications table, and `chord` is optional.
- **Timing:** `DEADLINE_SECONDS`, `LAUNCH_SECONDS` and `SETTLE_SECONDS`. If a slow app takes focus after the final switch, raise the second.

Rules cover the first window of each running app; later windows open where you are working. OmniWM's own restoration of
recently closed windows takes precedence over a rule.

### How opening a group behaves

- Apps with any managed window are left alone, including windows that are minimized or in native fullscreen.
- Missing apps open one at a time. One that fails is named in a notice, and the rest still open. If a launch does not
  report back within `LAUNCH_SECONDS`, the next app opens anyway. OmniWM refuses launches while Overview is open.
- A second press while the group is opening does nothing, unless every launch was refused. After the deadline, a press can
  ask a very slow app again.
- The final switch happens after a quiet period, or at the deadline.
- If you go to a workspace the group does not use, the final switch is skipped. Going to one it does use cannot be told
  apart from an app taking focus, so the final switch still happens. The same is true of the workspace you started from.
- If OmniWM's window list is incomplete (more than 256 windows, or 128 KiB), nothing opens.

## Settings for release 0.9.6

Edit the `settings.luau` that OmniWM generated. Do not replace the file with these fragments: a list you supply replaces
the whole default list, and one unknown key or bad value rejects the whole file. Keep all nine workspace rows, their `id`
values and the default `appRules`. Dismiss the Monitor Setup assistant, then confirm `routing.mode` is still `macOS`.

Values marked `DISCOVER` come from the host, with IPC enabled and the displays connected:

```sh
/Applications/OmniWM.app/Contents/MacOS/omniwmctl query displays    # name and uuid of each display
```

The display names below are from the owner's notes. Use the names OmniWM reports.

1. Set these existing values:

   | Setting | Value |
   | --- | --- |
   | `general.defaultLayoutType` | `"niri"` |
   | `general.ipcEnabled` | `true` |
   | `general.restoreReopenedAppWindows` | `true` |
   | `routing.mode` | `"macOS"` |
   | `focus.crossesMonitorAtEdge`, `focus.moveCrossesMonitorAtEdge` | `true` |
   | `clipboard.historyEnabled` | `false` |

2. Add the ranking. Name-only rows survive a port change; give a row a `displayUUID` only if two displays share a name.

   ```lua
   monitors = {
       ranking = {
           { name = "PA32QCV" },
           { name = "TYPE-C" },
           { name = "U32J59x" },
       },
   },
   ```

3. In `workspaces`, change only `monitorAssignment` in rows 8 and 9. The generated file has both on `main`.

   ```lua
   -- the row with name = "8"
   monitorAssignment = { type = "tertiary" },

   -- the row with name = "9"; a name alone does not match, so the UUID is required
   monitorAssignment = {
       type = "specificDisplay",
       output = { name = "LG Ultra HD", displayUUID = "DISCOVER-LG-UUID" },
   },
   ```

   If workspace 9 shows **(Disconnected)** after a cable or port change, the LG has a new UUID. Assign it again.

The release leaves the built-in display without a workspace when the lid is open at the desk. Keep the lid closed there,
or add the workspace 10 row below with a `specificDisplay` home and the built-in display's UUID.

## Settings for Dev, after WP6

**Only in `~/.config/omniwm-dev/settings.luau`.** Release 0.9.6, and the fork before WP6, reject the whole file if it
contains `type = "rank"`. Never copy Dev settings back to the release. Dev copies `settings.luau` from the release once;
`init.luau` must be copied by hand.

1. Replace the ranking with all eight displays. Disconnected rows are skipped, so one list serves desk and travel.

   ```lua
   monitors = {
       ranking = {
           { name = "PA32QCV" },
           { name = "TYPE-C" },
           { name = "U32J59x" },
           { name = "LG Ultra HD" },
           { name = "DISCOVER-BUILT-IN-NAME" },
           { name = "DISCOVER-IPAD-NAME" },
           { name = "DISCOVER-PORTABLE-1-NAME" },
           { name = "DISCOVER-PORTABLE-2-NAME" },
       },
   },
   ```

   Leave out rows you have not discovered yet. If the two portables report the same name, both need a `displayUUID`.

2. Change row 9, and add row 10 after it. The new `id` must stay the same from then on.

   ```lua
   -- the row with name = "9"
   monitorAssignment = { type = "rank", rank = 4 },

   -- new row
   {
       id = "B8285ACA-33BA-433B-AD3F-82E20EBAA5F2",
       layoutType = "niri",
       monitorAssignment = { type = "rank", rank = 5 },
       name = "10",
   },
   ```

   At the desk with the lid open, the built-in display is fifth and shows workspace 10. With the lid closed, or with fewer
   than five displays, workspace 10 falls back to a connected display and stays reachable. If a desk display is missing
   while the lid is open, the built-in display moves up to rank 4 and takes workspace 9.

3. Give workspace 10 shortcuts. The defaults cover only 1 to 9, and higher workspaces start unassigned. `Option + 0` and
   `Option + Shift + 0` are free by default. Action IDs count from zero, so workspace 10 is `.9`. Add these rows to the
   existing `hotkeys` list, or set them in **Settings > Keyboard Shortcuts**, where the rows appear once workspace 10
   exists. If the list already has these IDs, edit those rows, because a duplicate ID rejects the file.

   ```lua
   { binding = "Option+0", id = "switchWorkspace.9" },
   { binding = "Option+Shift+0", id = "moveToWorkspace.9" },
   ```

   `omniwmctl command switch-workspace 10` and the workspace bar also reach it.

The `rank` form matches the WP6 branch `wp6-display-ranks`. It has not been tried in a running Dev build yet.

## Roll back

- **Script only:** delete `init.luau` from the config folder, or copy the previous one back. OmniWM drops its rules and
  shortcuts at once. Windows stay where they are.
- **Everything:** quit OmniWM, move the config folder aside, and move the backup folder to its place.

## Not verified on the host

OmniWM is not installed yet, so nothing here has run in the live app: real app launches, focus timing, display names and
UUIDs, the recorder hotkey with a real `omnirec`, and conflicts with other shortcut tools.
