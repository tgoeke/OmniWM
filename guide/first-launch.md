# Open OmniSpaceWM for the First Time

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Allow about ten minutes for the first launch and the setup after it.

## Before You Start

Do this before step 3 of [Build the App](https://github.com/tgoeke/OmniSpaceWM/blob/main/README.md#build-the-app), because `make run` in that step also opens the app.

1. **Save your work.** OmniSpaceWM rearranges your open windows. `make run` first quits an OmniSpaceWM that is already running, with its Quake terminal.
2. **Close other window managers.** OmniSpaceWM looks for a list of them, such as the official OmniWM, AeroSpace, yabai and Amethyst. If it finds one, it shows **Conflicting Window Managers Detected** and waits until you quit that app. If the official OmniWM is running, `make run` stops before it installs anything.
3. **Turn off window shortcuts in other tools.** That check does not include Magnet or Raycast. If either has window shortcuts turned on, two tools can move the same window.
4. **Check one macOS setting.** In **System Settings > Desktop & Dock > Mission Control**, **Displays have separate Spaces** must be on. OmniSpaceWM does not manage windows while it is off. Changing it requires logging out and back in.

**If you already use the official OmniWM,** its settings stay as they are. OmniSpaceWM has its own and copies nothing. To start with your OmniWM settings, do this before `make run`, in Finder. If you set `XDG_CONFIG_HOME`, use that folder in place of `~/.config`.

1. If you have used OmniSpaceWM before, [quit it](pause-and-quit.md#quit).
2. In `~/.config`, create a folder `omnispacewm`, if there is none. If it already has a `settings.luau`, or helper files with the same names as yours, rename those to names that are not used yet.
3. Copy `settings.luau` from `~/.config/omniwm` into it. If that file loads helper files with `require`, copy those from the same folder too, to the same places. Without them, OmniSpaceWM rejects the settings.

## Open the App

The app is called **OmniSpaceWM**. `make run` puts it in the Applications folder inside your home folder (`~/Applications`) and opens it. After that, open it from there.

OmniSpaceWM has no Dock icon in normal use. Click the OmniSpaceWM button near the left end of its own bar to open its **status menu**. Its icon in the macOS menu bar opens the same menu, but the default bar covers that icon.

## Grant the Permissions

If the **OmniSpaceWM Permissions** window appears, look for **Granted** beside **Accessibility** and **Input Monitoring**. Use **Grant Access** for each of the two that is missing. **Screen Recording** is optional. macOS asks you to confirm each permission yourself.

| Permission | Needed? | What it is for | Without it |
| --- | --- | --- | --- |
| **Accessibility** | Required | Finding, focusing, moving and resizing windows | OmniSpaceWM does not start. If you remove the permission later, tiling and shortcuts stop |
| **Input Monitoring** | Required | Seeing keyboard, mouse and trackpad input, for shortcuts and gestures | OmniSpaceWM does not start. If you remove the permission later, that input no longer reaches it |
| **Screen Recording** | Optional | Window pictures in Overview and the window switcher, previews while you drag, and captured menu bar icons | Tiling still works, but those pictures are missing |

These are powerful permissions. Accessibility lets an app control other apps, and Input Monitoring lets it see what you type. You can remove them at any time in **System Settings > Privacy & Security**. Only you should grant them.

1. Click **Grant Access** in the Accessibility row and allow OmniSpaceWM in System Settings. The list there has a newer name: **System & App Protection Override**, or **Device Control and Data Access** before macOS 27.3. If OmniSpaceWM is not in the list, [add it by hand](#add-omnispacewm-by-hand).
2. Do the same for Input Monitoring.
3. Decide about Screen Recording. If you do not want it, you can turn on **Don't ask about Screen Recording again**.
4. Return to the permissions window. Each permission you gave should say **Granted**. If one does not, click **Check Again**.
5. Click **Start OmniSpaceWM**. Without Screen Recording, the button says **Continue Without Screen Recording**.

If you grant Screen Recording but pictures do not appear, quit OmniSpaceWM and open it again.

### Add OmniSpaceWM by Hand

Since macOS 27.3, the list for Accessibility may not show OmniSpaceWM. These steps come from our window tools, which need the same permission for Terminal. They have not been checked with OmniSpaceWM.

**On macOS 27.3 or later:**

1. Open **System Settings > Privacy & Security > System & App Protection Override**.
2. If OmniSpaceWM is not in the list, click **+**. If a menu opens, click **Choose App…**. Choose OmniSpaceWM in the Applications folder inside your home folder (`~/Applications`).
3. Choose what it may control:
   - **Only some apps:** click **Choose Apps**, choose each app, and select **Always** ("At Any Time") beside it. OmniSpaceWM can then arrange only the windows of those apps, even if its permissions window says **Granted**. To add an app later, click **ⓘ** beside OmniSpaceWM.
   - **All apps:** click **Override System Protections** ("Bypass System Protections"). Read and confirm each warning, click **Allow System & App Protection Override** and enter your password. OmniSpaceWM can then fully control your Mac, see every window, record everything you type and reach all your data.

**On macOS 27.0 to 27.2,** open **System Settings > Privacy & Security > Device Control and Data Access** and turn on OmniSpaceWM. If it is not in the list, add it with **+**. This always allows all apps.

Then go back to the permissions window and click **Check Again**.

---

**Next:** [Choose a Setup](choose-a-setup.md) · **Related:** [Permission Problems After an Update](permission-problems.md), [OmniSpaceWM Does Not Start, or Crashes](start-problems.md) · [All pages](README.md)
