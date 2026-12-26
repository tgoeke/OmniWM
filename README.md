# OmniSpaceWM configuration

`init.luau` is the script for OmniSpaceWM: app groups, native fullscreen return and the recorder hotkey. It gives no app a
fixed workspace, but it can move the new windows of a group to the workspace where you opened the group. `settings.luau`
is not kept here, because OmniSpaceWM writes it; the changes to make in it are listed below.

| Shortcut | Action |
| --- | --- |
| `Control + Option + Shift + W` | Record a layout problem with `osrec mark` |

No default OmniSpaceWM shortcut uses this chord. Magnet and Raycast were not checked; look there if it does nothing. There
are no app groups yet. Each one you add appears in the command palette as **Open Group: Name**, with a chord if you give it
one.

## Install

The settings folder is `~/.config/omnispacewm`, unless you set `XDG_CONFIG_HOME`. Then it is the folder that **Settings >
Advanced > Reveal Settings File** opens: use that one wherever this page says `~/.config/omnispacewm`.

Launch the app once first, so that the folder exists, and [make a
backup](https://github.com/tgoeke/OmniSpaceWM/blob/docs/guide/backup.md#make-a-backup) of it. The last step of the
backup opens the app again.

1. In Terminal, go to the folder that holds your `OmniSpaceWM` folder, and get the script:

   ```sh
   git clone --branch config --single-branch https://github.com/tgoeke/OmniSpaceWM.git config
   ```

2. Read `init.luau` in the new `config` folder. A script runs with your full rights, and OmniSpaceWM loads it as soon
   as it is in the settings folder.
3. In Finder, copy that file into `~/.config/omnispacewm`. If Finder says that an `init.luau` is already there, click
   **Stop**. Then add the parts that you want to the file that is already there.

From now on, edit the installed copy, `~/.config/omnispacewm/init.luau`. OmniSpaceWM reloads it when it changes. If it does
not load, a notice says why, **Issues Detected** in the status menu lists the error, and the last script that loaded keeps
running. When OmniSpaceWM starts with a script that does not load, nothing from it runs. If the script loads but a shortcut
fails later, the same notice appears and the new script stays active.

**To install a newer version:** put your groups and other changes into the new `init.luau`. In the settings folder, rename
the old file to a name that is not used yet, such as `init-old.luau`. Then do step 3 again. The script's shortcuts may stop
until the new file loads. If copying fails or an **init.luau error** appears, move any new `init.luau` out of the folder and
give the old file its name back.

## Check a changed script

This needs Xcode, the `OmniSpaceWM` folder in which you built the app, and the edited `init.luau` in the `config` folder. The
check reads that copy, not the installed one. It looks for the source beside `config`, under the name `OmniSpaceWM`. In the
folder that holds both, run:

```sh
OMNIWM_BRANCH=main config/tests/run.sh
```

This type-checks against the definitions in the `main` branch of your `OmniSpaceWM` folder. Then it runs the behavior tests
with a stub of the script interface `omniwm`, in the Luau VM from the same folder. For the definitions of the `dev` branch, use
`OMNIWM_BRANCH=origin/dev`. Without `OMNIWM_BRANCH`, it needs a local branch `dev`, which a new clone does not have. It needs the tools that `make setup`
installed when you built the app. The tests use their own group, so adding groups does not require changing them, and your
own groups are not tried.

## Add an app group

A group is a list of apps that open together on the workspace you are using. The list, `groups`, is in section 1 at the top
of the installed `init.luau` and starts empty. To add one, put a block like this between its braces:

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
- Missing apps open one at a time, without coming to the front. One that fails is named in a notice, and the rest still open.
  If a launch does not report back within `LAUNCH_SECONDS`, the next app opens anyway. OmniSpaceWM refuses launches while
  Overview is open.
- A second press opens nothing while an app from the group has no window yet, even if OmniSpaceWM refused its launch, because
  the script cannot tell a refused launch from a slow one. You can try again when the wait ends (`DEADLINE_SECONDS` after the
  last launch) and a notice names the missing apps.
- If OmniSpaceWM's window list is incomplete (more than 256 windows, or 128 KiB), nothing opens.

### If you switch workspace while a group opens

OmniSpaceWM puts a new window on the workspace in use when the window appears, or back where it was if the app was quit less
than two minutes ago. The script sends such windows to the workspace where you started the group. You normally stay where
you are; the last paragraph of this section gives the exceptions.

- A window moves about two seconds after the last group window opened (`SETTLE_SECONDS`), so that the app can finish taking
  focus first. If the new window had focus, focus returns to another window on your workspace.
- While the script waits for an app, any new window of that app can move, also one that you opened yourself. Once the app
  has a tiled window and that quiet time has passed, its later windows stay where they open. A floating window may be a
  splash screen, so the script keeps watching for the main one. An app that only opens floating windows, such as
  Calculator, is watched until the deadline.
- A window you have already moved or closed, or that is in native fullscreen, is left alone.
- If OmniSpaceWM refuses a move, for example while Overview is open, it shows a notice and the script tries again until the
  deadline.
- `DEADLINE_SECONDS` after the last launch, the script gives up. An app that opens later than that opens where you are.

Keep `focus.followsWindowToMonitor` at its default, `false`. If it is on, OmniSpaceWM follows a focused window that moves,
which would take you back to the group. An app that takes focus again after its window has moved can also take you there.

## Settings for OmniSpaceWM

**The `rank` form below needs our own build.** The official OmniWM, including release 0.9.7, rejects the whole file if it
contains `type = "rank"`. Never copy these settings to an official OmniWM.

Edit the `settings.luau` that OmniSpaceWM generated. Do not replace the file with these fragments: a list you supply replaces
the whole default list, and one unknown key or bad value rejects the whole file. Keep all nine workspace rows, their `id`
values and the default `appRules`. Finish the Welcome setup first, and also Monitor Setup if you have more than one
display connected. Their choices for layout, shortcuts, bar, animations and display routing are yours, so nothing here
overwrites them.

Set these existing values:

| Setting | Value |
| --- | --- |
| `general.ipcEnabled` | `true` |
| `general.restoreReopenedAppWindows` | `true` |

Two more are worth trying, and are off by default: `focus.crossesMonitorAtEdge` and `focus.moveCrossesMonitorAtEdge`. With
them on, focus or a moved window continues to the next display at a screen edge.

### Give every display a workspace

Every connected display needs at least one workspace. Monitor Setup, which needs at least two, makes sure of this for the
displays connected when you run it; the steps below do the same by hand. Beyond that, nothing here says which workspace
belongs where. The default settings give workspaces only to the main and secondary displays, so a third or later display
needs one from you.

Each row in `workspaces` has one `monitorAssignment`. Change only that value, and keep the rest of the row. In the row of the
workspace for the third display:

```lua
monitorAssignment = { type = "tertiary" },
```

In a different row, for the fourth display:

```lua
monitorAssignment = { type = "rank", rank = 4 },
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

  Use the names OmniSpaceWM reports. Two displays with the same name each need a `displayUUID` as well. This command lists
  both. It needs `general.ipcEnabled`, which is in the table above:

  ```sh
  "$HOME/Applications/OmniSpaceWM.app/Contents/MacOS/osctl" query displays --fields name,uuid --format json
  ```

- To have more than nine workspaces, click the plus button in **Settings > Workspaces**. By hand, copy a complete row,
  because OmniSpaceWM rejects the whole file if a row lacks `id`, `name`, `layoutType` or `monitorAssignment`. Give the copy
  a new `id` (`uuidgen` prints one) and the next number, in quotes, as `name`. Keep that `id` from then on.
- Default shortcuts cover workspaces 1 to 9. Set others in **Settings > Keyboard Shortcuts**.

The `rank` form matches the branches `main` and `dev`. It has not been tried in the running app yet.

## Roll back

- **Script only:** in the [settings folder](#install), normally `~/.config/omnispacewm`, rename `init.luau` to a name that is
  not used yet, such as `init.luau.off`. If you kept a previous one, give it the name `init.luau`. OmniSpaceWM drops its shortcuts at once. Windows stay where they are.
- **Everything:** see [Restore Everything](https://github.com/tgoeke/OmniSpaceWM/blob/docs/guide/backup.md#restore-everything).

## Not verified on the host

Nothing here has run in the live app: real app launches, whether every app opens a window when launched in the background,
focus while windows move between workspaces, the recorder hotkey with a real `osrec`, and conflicts with other shortcut
tools.

## License

MIT. See `LICENSE`. One part is not covered by it: the handler in `init.luau` that returns to a native fullscreen window
follows an example in OmniWM's documentation, which is GPL-2.0-only.
