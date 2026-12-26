# Remove Everything

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Do the steps in this order. Some features change things outside OmniSpaceWM, and they are easier to undo while it is running.

**Before step 1:**

- If you might return, [make a backup](backup.md#make-a-backup) now. Its last step opens OmniSpaceWM again, which you need for step 1. A backup made after step 1 would have those features turned off.
- If you use [custom folders](files.md#custom-folders-and-links), note them.

1. **Undo changes outside OmniSpaceWM,** if you used these features:
   - Turn off **Settings > General > Start at Login**.
   - Set **System-wide Window Corners** in **Settings > Appearance** to **macOS Default**.
   - Turn off Hidden Bar. Then turn off the **Workspace Bar** tile in the status menu, so that you can see the macOS menu bar, and check that your icons are back.
   - If you used app theming, follow [Stop Using App Theming](app-theming.md#stop-using-app-theming). Do this before step 6, which removes its backups.
   - If you installed the command-line tool, choose **Advanced > Remove CLI from PATH…** in the status menu.
2. Save your work, also in the Quake terminal, and **[quit OmniSpaceWM](pause-and-quit.md#quit).** If a window is missing, [rescue it](missing-window.md#rescue-windows-without-omnispacewm) now, and leave OmniSpaceWM closed.
3. **Remove the separate tools,** if you installed them. See [Remove osrec](osrec.md#remove-osrec), and [Remove](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/README.md#remove) for `gather-windows` and `parktest`. If you gave Terminal a permission for them, [take it back](https://github.com/tgoeke/OmniSpaceWM/blob/ospark/INSTALL.md#take-the-permission-back). Removing OmniSpaceWM's own permissions in step 5 does not do that.
4. **Move `~/Applications/OmniSpaceWM.app` to the Trash,** with any old copies that you kept.
5. **Remove its permissions.** In **System Settings > Privacy & Security**, remove OmniSpaceWM from Input Monitoring, Screen Recording and the list for Accessibility, which is called **System & App Protection Override** (**Device Control and Data Access** before macOS 27.3). Also remove it from Full Disk Access, Calendar, Reminders, Location, Bluetooth, Microphone, Automation and System Audio Recording, if you granted any of them. Full Disk Access is the broadest, so check that one.
6. **Move the settings and records to the Trash.** In Finder, press Command + Shift + G to go to each folder.

   | Folder | What it holds |
   | --- | --- |
   | `~/.config/omnispacewm` | Your settings, script and styles. If you keep the separate window tools and made an `ospark.json`, keep that file there |
   | `~/.local/state/omnispacewm` | Window positions, diagnostics, any clipboard history, app theming backups |
   | `~/Library/Application Support/works.summitcode.omnispacewm` | The IPC connection. It may not exist |

   If there is a folder `~/Library/Application Support/com.barut.OmniWM`, leave it there. It belongs to OmniWM, and other programs can keep files in it too.

Backups that you made stay until you delete them. You can also delete the source folders `OmniSpaceWM`, `config`, `osrec` and `ospark`, after you save any changes of your own. A signing certificate that you created stays in Keychain Access.

---

**Related:** [Back Up and Restore](backup.md), [Where Files Are](files.md), [Permission Problems After an Update](permission-problems.md) · [All pages](README.md)
