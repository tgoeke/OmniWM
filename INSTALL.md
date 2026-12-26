# Install and Use `gather-windows`

`gather-windows` brings back Mac windows that you can no longer see or reach, for example after you unplugged a display. It moves them to your main display.

You type its name in **Terminal**, an application that is already on your Mac. Every command here is ready to copy.

> [!WARNING]
> **This is an experimental personal project. Use it at your own risk.**
>
> - It moves the windows of your other applications. Save your work first.
> - It has been tested on one Mac only, and any macOS update can break it.
> - It comes without support or warranty.

## Before You Start

You need:

- **A Mac with Apple silicon and macOS 27 or later.** Choose Apple menu > **About This Mac**. The chip must be from Apple, such as "Apple M4", not Intel.
- **An administrator password** for this Mac.

See also [what it changes on your Mac](#what-it-changes-on-your-mac).

## 1. Download It

Open the [Releases page](https://github.com/tgoeke/OmniWM/releases). OmniWM is the larger project that this tool belongs to. You do not need it. Click the newest file whose name starts with `gather-windows` and ends with `.pkg`. Do not open it yet.

## 2. Check the Download

1. Press Command-Space, type `Terminal` and press Return.
2. Copy this command, paste it into Terminal and press Return:

   ```sh
   spctl --assess --verbose --type install ~/Downloads/gather-windows-*.pkg
   ```

   If macOS asks whether Terminal may open your Downloads folder, allow it. The answer must contain `accepted` and `Notarized Developer ID`. Then Apple has scanned the file, and nobody has changed it since.
3. If you like, also compare the checksum, a kind of fingerprint:

   ```sh
   shasum -a 256 ~/Downloads/gather-windows-*.pkg
   ```

   The long code must be the same as the checksum on the Releases page.

If Terminal says `no matches found`, the file is not in your Downloads folder, or Terminal may not look there. **If a check gives another answer, do not open the file.** Tell the person who sent you the link.

## 3. Install It

Double-click the file and follow the steps. On a Mac that is not supported, it installs nothing. Nothing opens at the end, and nothing runs in the background.

## 4. Give the Permission

`gather-windows` needs the macOS permission called Accessibility. **It goes to Terminal, not to `gather-windows`.** So other programs that you run in Terminal can then use it too, for example to click and type in your applications. If that worries you, [take it back](#take-the-permission-back) after each use.

1. Open **System Settings > Privacy & Security > Accessibility**.
2. Turn on **Terminal**. If it is not in the list, click **+** and choose it in Applications > Utilities.

If you use another terminal application, turn that on.

## 5. Look First

This lists how many windows of each application would move, and moves nothing:

```sh
gather-windows --dry-run
```

If it still asks for the permission, quit Terminal, open it again and repeat the command. [What the Messages Mean](#what-the-messages-mean) explains every answer.

## 6. Bring the Windows Back

Save your work. Then run:

```sh
gather-windows
```

Do not touch the windows until it ends, usually within about eight seconds. There is no undo, but you can drag them anywhere. A missing one may be behind another.

## What It Cannot Do

- **It checks only the desktops that you see now.** macOS calls them Spaces. For a window on another one, switch to it and run the command again.
- **It leaves minimized, fullscreen and hidden windows alone.** To see a minimized window, click it in the Dock.
- **It does not move dialogs or panels,** but it says if one is out of reach.

## Move All Windows

This moves **all** ordinary windows to the main display, also those that you can see. **One can then completely cover another.**

```sh
gather-windows --all
```

To look first, add `--dry-run` at the end.

## What the Messages Mean

Numbers and names are examples. Most runs end with the first two messages.

| Message | What It Means | What to Do |
| --- | --- | --- |
| `Skipped: 2 minimized, 0 fullscreen, 1 in hidden applications.` | It left these windows alone | Nothing |
| `Only the Spaces in view were checked. For a window on another Space, switch to it and run this again.` | It cannot see your other desktops | If a window is still missing, switch to its desktop and run the command again |
| `No window is out of reach.` | It found nothing to bring back | Nothing. If a window is missing, look at the two messages above |
| `Would move 2 windows to the main display:` | The list of `--dry-run`. Nothing was moved | To move them, run `gather-windows` |
| `Moved 2 windows to the main display:` | It worked | Nothing |
| `Every window is already on the main display.` | `--all` found nothing to move | Nothing |
| `Terminal needs the Accessibility permission to move windows.` | macOS does not allow it yet | Follow [step 4](#4-give-the-permission) |
| `zsh: command not found: gather-windows` | It is not installed, or the name has a typing mistake | Copy the command from this page. If that does not help, repeat step 3 |
| `gather-windows: unknown option --dryrun` | The part after the name has a typing mistake. Nothing was moved | Copy the command from this page |
| `Moved 1 window to the main display, but not wholly into view, or with the wrong size:` | The application did not accept the place or the size | Drag the window or change its size yourself |
| `Could not move 1 window:` | The window did not move, or moved back | Run it again. If that does not help, save your work, quit the application and open it again |
| `Could not finish with 1 window in time. It may have moved, or may still move:` | The application is slow or frozen | Wait a moment, then run it again |
| `Notes did not answer, so its windows could not be checked.` | The application is frozen or very busy | Wait until it reacts, or quit it and open it again. Then run the command again |
| `Notes does not report 1 window out of reach, so this command cannot move it. Quit Notes and open it again.` | The application does not tell macOS about this window | Save your work, quit the application and open it again |
| `Notes has 1 more window out of reach. It may be a sheet, which follows its window. If it does not come back with the others, quit Notes and open it again.` | Probably a dialog that is attached to a window | Bring the other windows back first. If it is still missing, quit the application and open it again |
| `Notes has 1 dialog or panel out of reach. This command does not move dialogs or panels.` | A small extra window is out of reach | Switch to the application and press Escape, which closes many dialogs. Or quit it and open it again |
| `Notes has 1 window that went out of reach during this run. Run this again.` | A window was opened or moved meanwhile | Run it again |
| `The displays changed during this run, or macOS did not answer. Run this again, because what follows may be out of date.` | A display was connected, disconnected or moved | Wait until the displays are steady, then run it again |
| `macOS gave no complete window list, so some windows that applications do not report could not be checked.` | It could not check everything | Run it again. If the message stays, report it |
| `OmniWM is running, and it would move the windows again.` | OmniWM is an application that arranges windows | Quit OmniWM, then run the command again |
| `No visible display was found.` | macOS reports no display that shows a picture | Wake or connect a display, then run it again |
| `macOS did not answer. Nothing was moved.` | macOS is very busy | Wait a moment and run it again. If the message stays, restart the Mac |
| `Mistakes in the settings file` | Only if you made a settings file. The normal settings were used | Correct the file or delete it. See [Settings](docs/settings.md) |
| `There is no log of this run` or `The log of this run is not complete` | The log could not be written. The windows are not affected | Nothing. If it stays, check if your disk is full |

## Take the Permission Back

Open **System Settings > Privacy & Security > Accessibility** and turn off **Terminal**. `gather-windows` needs it again the next time.

## Update It

It does not look for updates. This shows your version:

```sh
gather-windows --version
```

If the [Releases page](https://github.com/tgoeke/OmniWM/releases) has a newer one, delete the old file from Downloads and repeat steps 1 to 3. That replaces the old version.

## Remove It

Run these four commands in Terminal, one after the other. They delete only what the installer added. Terminal asks for your password, but shows nothing while you type it.

```sh
sudo rm /usr/local/bin/gather-windows
```

```sh
sudo rm /usr/local/share/doc/gather-windows/{Instructions.txt,LICENSE}
```

```sh
sudo rmdir /usr/local/share/doc/gather-windows
```

```sh
sudo pkgutil --forget omnipark.gather-windows
```

The first three print nothing if they worked. The last one says `Forgot package`.

Then [take the permission back](#take-the-permission-back). To delete the logs too, choose **Go > Go to Folder** in Finder, paste `~/Library/Logs`, and move the folder `omnipark` to the Trash.

## What It Changes on Your Mac

- **Windows:** it moves them, and makes one smaller if it is too large for the display.
- **Logs:** each run writes one small text file in `~/Library/Logs/omnipark`, but `--dry-run` writes none. It has application names, the places of windows, and when you clicked or pressed a key during the run. That can explain why a window moved. It never has window titles or what you typed. The newest 50 are kept.
- **Network:** it sends nothing.

## Report a Problem

Tell the person who sent you the link. Reports on GitHub are turned off. Send the version, the command and the message. A log can help too, but read it first.
