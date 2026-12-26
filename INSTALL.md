# Install and Use `gather-windows`

> [!WARNING]
> **This is an experimental personal project, without support or warranty.** It has been tested on one Mac only, and any macOS update can break it.

**There is no installer package yet.** Until there is one, [build the tools from source](README.md#install), skip steps 1 to 3 and go on with [step 4](#4-give-the-permission). To update or remove what you built, use [Update](README.md#update) and [Remove](README.md#remove) there, not the parts of this page.

`gather-windows` brings back Mac windows that you can no longer see or reach, for example after you unplugged a display. It moves them to your main display. You type its name in **Terminal**, which is already on your Mac.

## Before You Start

You need:

- **A Mac with Apple silicon and macOS 27 or later.** Choose Apple menu > **About This Mac**. The chip must be from Apple, such as "Apple M4", not Intel.
- **An administrator account** on this Mac, and its password.

Read also [what it changes on your Mac](#what-it-changes-on-your-mac).

## 1. Download It

When there is a package, open the [Releases page](https://github.com/tgoeke/OmniSpaceWM/releases). It belongs to a larger project, OmniSpaceWM, that you do not need. Click the newest file named `gather-windows-….pkg`, but do not open it yet.

## 2. Check the Download

Press Command-Space, type `Terminal` and press Return. Then make two checks.

**If macOS says "Possible malware, Paste blocked",** it warns you because you rarely use Terminal. Click **Paste Anyway** only if you copied the command from here and trust the sender of this page. If it says "Malware Detected", stop.

**Did Apple check it?** Paste this command, but do not press Return yet:

```sh
spctl --assess --verbose --type install
```

Type a space, drag the file from Finder into the Terminal window, and press Return. Go on only if the answer contains `accepted` and `Notarized Developer ID`.

**Is it the right file?** Do the same with this command:

```sh
shasum -a 256
```

Go on only if all 64 characters of the long code match the checksum on the Releases page.

**After any other answer, do not open the file.** Tell whoever sent you the link.

## 3. Install It

Double-click the same file and follow the steps. macOS asks for your password. Nothing opens at the end, and nothing runs in the background.

**If it says "Another program has this name",** the file `/usr/local/bin/gather-windows` is there already and did not come from this package. Nothing has changed yet. To keep the file, close the message and quit Installer with Command-Q. If you go on, the file is replaced.

**It cannot notice every other program.** If you installed `gather-windows` from a package before, and later put something else in its place, move that away first. The same goes for a link to a program on another disk. With the `installer` command in Terminal nobody can answer: it prints the warning and replaces the file.

## 4. Give the Permission

`gather-windows` works only if Terminal may control other applications. **The permission goes to Terminal, so other programs that you run there can use it too.**

**On macOS 27.0 to 27.2,** open **System Settings > Privacy & Security > Device Control and Data Access** and turn on Terminal. If it is not in the list, add it with **+**. This gives the full permission, described below.

**On macOS 27.3 or later:**

1. Open **System Settings > Privacy & Security > System & App Protection Override**.
2. Click **+**. If a menu opens, click **Choose App…**. Choose Terminal in Applications > Utilities.
3. Click **Choose Apps** and choose each application whose window could be missing. Select **Always** ("At Any Time") beside it, because `gather-windows` does not wait long for your answer.

**To add another application later,** or if Terminal was in the list before, click **ⓘ** beside Terminal, add it, and click **Done**.

**The full permission is the last resort.** With it, programs in Terminal can fully control your Mac, see every window, record everything you type and reach all your data. **If Terminal was in the list before, do not do this:** its earlier choices would be lost.

Otherwise, remove Terminal with **−** and add it again, but click **Override System Protections** ("Bypass System Protections"). Read and confirm each warning, click **Allow System & App Protection Override** and enter your password. [Take it back](#take-the-permission-back) right after step 6.

## 5. Look First

This lists how many windows of each application would move, and moves nothing:

```sh
gather-windows --dry-run
```

If it still asks for the permission, quit Terminal, open it again and repeat the command. It also names the applications that Terminal may not control. If the missing window could belong to one, add it as in step 4.

## 6. Bring the Windows Back

**Save your work first. There is no undo,** but you can drag the windows afterwards. A window that is too large for the display gets smaller. Do not touch the windows until the result appears, usually within eight seconds. Run:

```sh
gather-windows
```

If one is still missing, look behind the others.

## What It Cannot Do

- **It checks only the desktops (Spaces) that you see now.** For a window on another one, switch to it and run the command again.
- **It leaves minimized, fullscreen and hidden windows alone.**
- **It does not move dialogs or panels,** but it says if one is out of reach.

## Move All Windows

This would move **all** ordinary windows to the main display, also those that you can see. Look first:

```sh
gather-windows --all --dry-run
```

Then move them. **One can completely cover another, and there is no undo:**

```sh
gather-windows --all
```

## What the Messages Mean

`Moved` names the applications whose windows came back. Other lines name what could not be moved or checked. Numbers and names here are examples.

| Message | What to Do |
| --- | --- |
| `Would move 2 windows to the main display:` | Nothing has moved yet. To move them, repeat the same command without `--dry-run` |
| `Terminal needs permission to control other applications.` | Follow [step 4](#4-give-the-permission) |
| `Terminal may not control Notes, so its windows could not be checked.` | If the missing window could belong to Notes, click **ⓘ** beside Terminal in the list of [step 4](#4-give-the-permission) and add Notes. Otherwise nothing |
| `zsh: command not found: gather-windows` | Run `/usr/local/bin/gather-windows --dry-run`, or `~/.local/bin/gather-windows --dry-run` if you built it from source. If that works, use this longer name in every command, and keep what follows it, such as `--dry-run`. If it is not found either, install it again |
| `gather-windows: unknown option --dryrun` | Copy the command from this page |
| `Moved 1 window to the main display, but not wholly into view, or with the wrong size:` | Drag the window or change its size yourself |
| `Could not move 1 window:` | Run it again. If that does not help, save your work, quit the application and open it again |
| `Could not finish with 1 window in time. It may have moved, or may still move:` | Wait a moment, then run it again |
| `Notes did not answer, so its windows could not be checked.` | If you used **Choose Apps**, first check that **Always** is selected for it. Wait until the application reacts, or quit it and open it again. Then run the command again |
| `Notes does not report 1 window out of reach, so this command cannot move it. Quit Notes and open it again.` | Save your work first, then do what it says |
| `Notes has 1 more window out of reach. It may be a sheet, which follows its window. If it does not come back with the others, quit Notes and open it again.` | A sheet is a dialog attached to a window. Bring the other windows back first |
| `Notes has 1 dialog or panel out of reach. This command does not move dialogs or panels.` | Switch to the application and press Escape, which closes many dialogs. Or quit it and open it again |
| `Notes has 1 window that went out of reach during this run. Run this again.` | Run it again |
| `The displays changed during this run, or macOS did not answer. Run this again, because what follows may be out of date.` | Wait until the displays are steady, then run it again |
| `macOS gave no complete window list, so some windows that applications do not report could not be checked.` | Run it again. If the message stays, report it |
| `OmniSpaceWM is running, and it would move the windows again.` | Quit the window manager that the message names, OmniSpaceWM or OmniWM. Then run the command again |
| `No visible display was found.` | Wake or connect a display, then run it again |
| `macOS did not answer. Nothing was moved.` | Wait a moment and run it again. If the message stays, restart the Mac |
| `Mistakes in the settings file` | Only if you made a settings file: correct it or delete it. See [Settings](docs/settings.md) |

## Take the Permission Back

Take back only what you added for this, in the list of [step 4](#4-give-the-permission):

- **You added or turned on Terminal for this:** select **Terminal** and click **−**. Before macOS 27.3, turn it off instead.
- **Terminal was on or in the list before:** leave it there. On macOS 27.3 or later, click **ⓘ** beside it and remove only the applications that you added.

## Update It

**Only for the installer package.** If you built it from source, see [Update](README.md#update).

This shows your version:

```sh
gather-windows --version
```

If the [Releases page](https://github.com/tgoeke/OmniSpaceWM/releases) has a newer one, repeat steps 1 to 3 with it.

If you still see the old version, this shows the one that you installed. Use this longer name in every command, and keep what follows it, such as `--dry-run`:

```sh
/usr/local/bin/gather-windows --version
```

## Remove It

**Only for the installer package.** If you built it from source, see [Remove](README.md#remove).

Paste these commands one at a time, and press Return after each. First check that nothing else has replaced the program since. **If this prints anything, stop,** because the next commands would delete something else:

```sh
codesign --verify -R='identifier "works.summitcode.omnispacewm.gather-windows" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13]' /usr/local/bin/gather-windows
```

Terminal may ask for your password, but shows nothing while you type it. **If one of the next two fails, stop** and ask whoever sent you the link.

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
sudo pkgutil --forget works.summitcode.omnispacewm.gather-windows
```

The first three of these print nothing if they worked. `Directory not empty` means that a file of your own is there, which may stay. The folder `/usr/local/share/doc` stays too, because other programs use it. Then [take the permission back](#take-the-permission-back).

To delete the logs too, choose **Go > Go to Folder** in Finder and paste `~/Library/Logs/omnispacewm/ospark`. Move only the files with `-gather-windows-` in their names to the Trash.

## What It Changes on Your Mac

- **Windows:** it moves them, and makes one smaller if it is too large for the display.
- **Logs:** a run without `--dry-run` writes a small text file in `~/Library/Logs/omnispacewm/ospark`. It has application names, the places of windows, and when you clicked or pressed a key during the run. It never has window titles or what you typed.
- **Network:** the command sends nothing. The download comes from GitHub, and macOS may ask Apple about the file.

## Report a Problem

Tell the person who sent you the link, with the version, the command and the message. Reports on GitHub are turned off. A log can help too, but read it first.
