# A Shortcut Does Nothing

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Work through these in order.

1. **Look for "Secure Input is on" in the status menu.** Apps use this macOS protection while you type a password. Click the row to see which app macOS names. If it stays on, quit that app. While it is on:
   - These shortcuts are paused: Option, or Option + Shift, with a letter, number or symbol; shortcuts for only the left or right modifier keys; and Hyper shortcuts, if a **System Hyper Trigger** is set.
   - Other shortcuts with Control or Command keep working.
2. **Look for "Resume Shortcuts" in the status menu.** If it is there, shortcuts are paused. Click it.
3. **Check whether the shortcut has keys at all.** Open **Settings > Keyboard Shortcuts** and search for the action. Many actions are **Unassigned** by default, and the [setup you chose](choose-a-setup.md#the-welcome-window) can clear more.
4. **Check for a clash.** In **Settings > Troubleshooting**, "Hotkey unavailable" means that two OmniSpaceWM actions share the keys, or that macOS or another app already uses them. Choose different keys for one of them.
5. **Check other shortcut tools.** OmniSpaceWM does not warn you about apps such as Magnet or Raycast. If one of them uses the same keys, change one side.
6. **Check your script.** "Shortcuts overridden by init.luau" means that your `init.luau` script uses the same keys. The script wins.
7. **Check Input Monitoring.** This is the macOS permission that lets OmniSpaceWM receive keys and mouse input. **Settings > Keyboard Shortcuts** shows its status next to **Input Monitoring**. If it is not granted, click **Request Permission**.
8. If the health list says "Some input features are unavailable", click **Try Again**. If that fails, quit and reopen OmniSpaceWM.

Some shortcuts work in only one layout. If an action does nothing in one workspace but works in another, compare their layouts.

**Control + Option + Space** is also a macOS shortcut for changing the keyboard input source. If both happen, turn off the macOS one in **System Settings > Keyboard > Keyboard Shortcuts > Input Sources**.

---

**Next:** [Windows Do Not Tile](tiling-problems.md) · **Related:** [Change a Shortcut](change-a-shortcut.md), [Permission Problems After an Update](permission-problems.md) · [All pages](README.md)
