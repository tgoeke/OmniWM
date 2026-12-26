# Open a Group of Apps

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

An **app group** is a list of apps that open together on the workspace that you are using. Groups come from a ready-made script, `init.luau`, on the [`config`](https://github.com/tgoeke/OmniSpaceWM/tree/config) branch of this project.

**The script has passed tests against a simulated OmniSpaceWM. It has never been tried with real apps in the running app,** so try one small group first.

## Install the Script

1. Start OmniSpaceWM once, so that its settings folder exists.
2. [Make a backup](backup.md#make-a-backup) of that folder. Its last step opens OmniSpaceWM again.
3. In Terminal, go to the folder that holds your `OmniSpaceWM` folder, and get the script:

   ```sh
   git clone --branch config --single-branch https://github.com/tgoeke/OmniSpaceWM.git config
   ```

4. Read `init.luau` in the new `config` folder. A script runs with your full rights, and OmniSpaceWM loads it as soon as it is in the settings folder. Even without groups, this one [does two things](#what-else-the-script-does).
5. In Finder, copy that file into `~/.config/omnispacewm`. If Finder says that an `init.luau` is already there, click **Stop**. Then add the parts that you want to the file that is already there.

The script starts with no groups to open. It gives no app a fixed workspace, but it can move the new windows of a group to the workspace where you opened the group.

## Add a Group

In `~/.config/omnispacewm/init.luau`, find `local groups` in section 1 near the top of the file. Put a block like this between its braces:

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

| Part | Meaning |
| --- | --- |
| `name` | What you see in the command palette and in notices |
| `chord` | The shortcut. Leave this line out if you do not want one |
| `apps` | The apps, in the order they open |
| `bundleId` | The app's exact internal name, including capitals |

To find a bundle ID, run this with the app's own name. Some apps are in another folder, such as `/System/Applications`.

```sh
defaults read "/Applications/Name.app/Contents/Info" CFBundleIdentifier
```

Save the file. To open the group, press its shortcut, or press Control + Option + Space, then Command + 4, and type "Open Group".

## What Opening a Group Does

- It opens only the apps that have no window yet. An app that already has a window stays where it is.
- Apps open one at a time and do not come to the front.
- If an app cannot open, a notice names it and the others still open.
- If you switch workspace while the apps are opening, the script tries to send their new windows to the workspace where you started. Focus can follow a moved window. A window that you moved, or one in native macOS fullscreen, stays where it is.
- It stops waiting 30 seconds after the last app was started. An app that is slower than that opens wherever you are.

## What Else the Script Does

- **It records layout problems.** Control + Option + Shift + W asks the [`osrec` recorder](osrec.md) to note one. This needs `osrec`.
- **It goes to fullscreen windows.** When you switch to a workspace and OmniSpaceWM selects a window that is in native macOS fullscreen, the script takes you to that window.

## Change the Script Later

**To install a newer version:** put your groups and other changes into the new `init.luau`. In the settings folder, rename the old file to a name that is not used yet, such as `init-old.luau`. Then do step 5 above. The shortcuts of the script may stop until the new file loads. If copying fails or an **init.luau error** appears, move any new `init.luau` out of the folder and give the old file its name back.

**To check a script before you install it,** you need Xcode, the `OmniSpaceWM` folder in which you built the app, and the edited `init.luau` in the `config` folder. Run this in the folder that holds both. The check looks for the source beside `config`, under the name `OmniSpaceWM`:

```sh
OMNIWM_BRANCH=main config/tests/run.sh
```

It finds errors in your script and runs simulated examples. It does not try your own groups.

---

**Next:** [Control OmniSpaceWM from Terminal](command-line.md) · **Related:** [Add Your Own Script](init-script.md), [Record Layout Problems with osrec](osrec.md), [Back Up and Restore](backup.md) · [All pages](README.md)
