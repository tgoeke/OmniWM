# Back Up and Restore

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

A backup is a copy of your settings folder. Make one before you edit a file by hand, install a style or script, or put in a new build.

These steps use the default folders. If you use [custom folders or links](files.md#custom-folders-and-links), read that first.

## Make a Backup

1. Save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit), so that the copy has your latest changes.
2. In Finder, press Command + Shift + G, type `~/.config` and press Return.
3. Select the `omnispacewm` folder and press Command + D. Finder puts a copy beside it.
4. When the copy is finished, add the date and time to its name. If Finder reports an error, delete the copy and try again.
5. To keep what OmniSpaceWM remembers too, repeat steps 2 to 4 in `~/.local/state`. That folder is also called `omnispacewm`.
6. Open OmniSpaceWM again.

The folder exists only after OmniSpaceWM has run once. The settings folder holds your settings, script, styles and palette, and `ospark.json`, if you made that file for the separate window tools. The state folder holds remembered window positions, clipboard history, and the [original files of other apps](app-theming.md) that app theming replaced. If you set `XDG_CONFIG_HOME`, `ospark.json` is not in your settings folder but in `~/.config/omnispacewm`, so copy it separately. Files that `settings.luau`, `init.luau` or one of their helper files loads with `require` can be outside the settings folder. Follow each path from the file that names it. Copy every such file separately too, and note its place. Neither folder holds:

- the permissions that you gave OmniSpaceWM in macOS System Settings
- **Start at Login** and **System-wide Window Corners**, which macOS stores

Keep your backups private.

## Restore One File

Use this if `settings.luau` or `init.luau` is wrong.

1. Save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit).
2. In `~/.config/omnispacewm`, rename the wrong file, if it is there, to a name that is not used yet, such as `settings-old.luau`. If you also want to restore helper files that it loads with `require`, rename those in the same way.
3. Copy the same files from your backup to the same places. If you had no script before, skip this step for `init.luau`.
4. Open OmniSpaceWM.

**If step 3 or 4 goes wrong,** quit OmniSpaceWM if it is running, delete the new copies, and give the old files their names back.

## Restore Everything

Do this in the same order if you removed the app. Then it opens for the first time with your own settings.

1. If OmniSpaceWM is running, save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit).
2. **Copy the backups.** In `~/.config`, select your backup and press Command + D. If you also made a backup in `~/.local/state` at that time, do the same there. **Wait until every copy is finished.** If Finder reports an error, delete the new copies and stop. OmniSpaceWM's own folders have not changed.
3. **Swap the settings.** In `~/.config`, if there is an `omnispacewm` folder, rename it to a name that is not used yet, such as `omnispacewm-old` with the date. Then rename the new copy to `omnispacewm`.
4. **Swap the state,** if you copied it. Do step 3 in `~/.local/state`.
5. **Put back files that you saved separately,** if any: helper files, and `ospark.json`, which belongs in `~/.config/omnispacewm`. If a file is already there, rename it first to a name that is not used yet.
6. Open OmniSpaceWM. **If you removed the app,** first save your work and quit the official OmniWM if it is running. Then run `make run` in your `OmniSpaceWM` folder, or [build the app](https://github.com/tgoeke/OmniSpaceWM/blob/main/README.md#build-the-app) again if you deleted that folder. That also opens it. [Give it the permissions](first-launch.md#grant-the-permissions) again.
7. Check your workspaces and shortcuts. When all is well, move the old folders and files to the Trash.

**If one of steps 3 to 7 goes wrong,** go back to what you had. Quit OmniSpaceWM if it is running. In each folder where `omnispacewm` is now the restored copy, rename it to an unused name. Then give each old folder that you renamed its name back. Do the same with each file of step 5.

## Start Again with the Defaults

1. Save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit).
2. In `~/.config`, rename the `omnispacewm` folder to a name that is not used yet, such as `omnispacewm-old` with the date.
3. Open OmniSpaceWM. It creates a new folder with default settings.
4. If the old folder has an `ospark.json`, copy it to the new one. It belongs to the separate window tools.

---

**Related:** [Edit the Settings File](settings-file.md), [Update the App](update.md) · [All pages](README.md)
