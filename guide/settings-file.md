# Edit the Settings File

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Your settings live in `~/.config/omnispacewm/settings.luau`. The `~` means your home folder. The Settings window and this file are two views of the same settings.

To open it, choose **Settings > Advanced > Edit Settings File…**. The same action is under **Advanced** in the status menu. **Reveal Settings File** shows it in Finder instead.

## Rules for Editing by Hand

- [Make a backup](backup.md#make-a-backup) first.
- Change values that are already there. Do not replace the file with a fragment from these pages.
- Keep the commas, quotes and braces.
- A list that you supply replaces the whole default list. If you leave only one entry in `workspaces`, you have one workspace. The same goes for `appRules`. To add a workspace, use [Settings](workspaces.md#add-or-delete-a-workspace), which writes a complete entry.
- Keep each `id` value as it is. OmniSpaceWM uses it to recognize the entry.
- Never copy your settings to the official OmniWM. It can [reject the whole file](display-order.md#ranks-in-the-settings-file).

## Change a Value

OmniSpaceWM creates the file with every default value the first time it runs. A setting looks like this:

```lua
gaps = {
    size = 16,
},
```

To change the space between windows, change `16` to another number and save. The gaps change right away. You do not need to restart.

## When the File Has a Mistake

OmniSpaceWM checks the whole file each time you save it. One unknown name or bad value makes it reject everything, including your other edits in the same save.

| What you see | What it means | What to do |
| --- | --- | --- |
| **Invalid settings left untouched**, with the reason | You saved a mistake while OmniSpaceWM was running. It keeps the last working settings. Changes in the Settings window are not saved until the file is fixed | Click **Edit Settings File**, fix the reported line and save |
| All workspaces and shortcuts look like the defaults after a start | OmniSpaceWM started with a broken file. It uses the default for every setting, and has not changed your file | Do not set everything up again. Fix the file and save, or [restore your copy](backup.md#restore-one-file) |
| A message that the file is missing | The file was deleted while OmniSpaceWM was running. It keeps the working values in memory | Put a copy back. **Edit Settings File** creates a new file with defaults if there is none |
| **Settings writes blocked** | OmniSpaceWM cannot safely write the file | Fix the problem in the message, then restart OmniSpaceWM |
| **init.luau error** | The mistake is in your script, not in this file | See [When a Script Has a Mistake](init-script.md#when-a-script-has-a-mistake) |

**Fix a broken `settings.luau` before you quit OmniSpaceWM,** so that it does not start with the defaults.

You may see a **Code** mark beside a control in Settings. It means that the value in the file is calculated rather than typed. OmniSpaceWM asks before it replaces the calculation.

---

**Next:** [App Rules](app-rules.md) · **Related:** [Change Settings](settings.md), [Back Up and Restore](backup.md), [Where Files Are](files.md) · [All pages](README.md)
