# Change a Shortcut

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

If a shortcut does nothing, see [A Shortcut Does Nothing](shortcut-problems.md).

## Assign, Clear or Reset

A shortcut needs at least one modifier key (Control, Option, Shift or Command), except for the function keys. You can also press an extra mouse button instead of keys.

1. Open **Settings > Keyboard Shortcuts**.
2. Type part of the command's name, or a shortcut, in the search field.
3. Click the shortcut button next to the command. It shows **Press keys or a mouse button...**
4. Press the new combination, which is saved at once, or press Escape to cancel.

If you may want your shortcuts back, [make a backup](backup.md#make-a-backup) before you reset everything.

| Control | What it does |
| --- | --- |
| Small x next to the shortcut | Clears it. The command stays available in the Command Palette |
| Reset button at the end of the row | Restores the default for that command |
| **Either**, **Left**, **Right** | Accepts the modifier keys on either side of the keyboard, or only on the side you choose |
| **Reset to Defaults**, under **Controls** | Restores **all** shortcuts and the Hyper key settings. Your own shortcuts are lost. OmniSpaceWM asks first |

## The Hyper Key

Hyper is a name for four modifiers held together: Control + Option + Shift + Command. Few apps use that combination, so it is a good source of free shortcuts. **System Hyper Trigger**, at the top of the page, lets one key such as Caps Lock act as Hyper while you hold it. It is off by default and needs the Input Monitoring permission.

## How Conflicts Are Shown

| What you see | What it means | What to do |
| --- | --- | --- |
| A **Hotkey Conflict** message with **Replace** and **Cancel** | Another OmniSpaceWM command uses this combination. The message names it | **Replace** gives the shortcut to the new command and **clears it from the old one**. **Cancel** changes nothing |
| A **Hotkey Conflict** message with only **OK** | The combination cannot be used here. For example, the mouse button is already the Hyper trigger or opens Overview | Choose another, or free the button first |
| An orange triangle and "already assigned to another OmniSpaceWM command" | Two commands have the same shortcut, for example after you edited the settings file | Change one of them |
| An orange triangle and "may be reserved by the system" | OmniSpaceWM could not register the shortcut. macOS may be using it | Choose another, or turn it off in **System Settings > Keyboard > Keyboard Shortcuts** |
| "OmniSpaceWM could not capture input" | OmniSpaceWM cannot listen to the keyboard | Check the Input Monitoring status on the same page, then open **Settings > Troubleshooting** |
| **Paused during Secure Input** | The shortcut stops while a password field or similar is active | Use a shortcut that includes Control or Command. It must also be set to **Either**, not **Left** or **Right**, and must not be a Hyper shortcut |
| "Shortcut overridden by init.luau" | Your script file uses the same keys, and the script wins | Change it in `init.luau` |
| "The Command Palette uses this shortcut while it is open", or the same for Overview | Not an error. The keys do something else in that view | Nothing, unless it bothers you |

OmniSpaceWM does not reliably detect shortcuts that belong to other apps, such as Magnet or Raycast. If a shortcut does nothing, or two things happen at once, look for the same keys in your other apps, especially window managers and launchers.

---

**Related:** [Keyboard Shortcuts](shortcuts.md), [A Shortcut Does Nothing](shortcut-problems.md), [Add Your Own Script](init-script.md) · [All pages](README.md)
