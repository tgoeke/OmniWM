# Add Your Own Script

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

`init.luau` is an optional script in the same folder as `settings.luau`. OmniSpaceWM does not create it. It adds things that Settings cannot, such as one shortcut that opens several apps.

The script can start any program with your full rights. Use only code that you wrote or have read and trust.

## Your First Line

1. Choose **Settings > Advanced > Reveal Settings File**. Open `init.luau` beside it, or create it as a plain text file.
2. Add this line at the end:

   ```lua
   omniwm.keymap.set("Control+Option+T", omniwm.cmd.switchWorkspace(2))
   ```

3. Save the file, then press Control + Option + T. OmniSpaceWM switches to workspace 2.

Delete the line and save to remove the shortcut. If Settings uses the same keys, the script wins while the line is there, and a notice tells you so.

## When a Script Has a Mistake

OmniSpaceWM shows a notice titled **init.luau error**, with the file, usually the line, and an **Edit init.luau** button. Your settings are not affected. Fix the mistake and save, and the notice goes away.

What still runs depends on when the mistake shows up:

- **When you save:** the new version does not load, and the last working version keeps running.
- **When OmniSpaceWM starts:** nothing from the script runs.
- **Later, when you press a shortcut or something happens that the script reacts to:** the version you saved stays active, but that action may not finish. **Settings > Keyboard Shortcuts** lists the error too.

The notice **Shortcuts overridden by init.luau** is not a mistake in the script. It means that the script and Settings use the same keys. Remove one of them if you did not intend it.

## Turn Off the Script

In the settings folder, rename `init.luau` to a name that is not used yet, such as `init.luau.off`. To turn it on again, rename it back. Its shortcuts and palette commands disappear. Windows stay where they are, and your other settings are not affected.

For a ready-made script, see [Open a Group of Apps](app-groups.md).

---

**Next:** [Open a Group of Apps](app-groups.md) · **Related:** [Edit the Settings File](settings-file.md), [Back Up and Restore](backup.md) · [All pages](README.md)
