# Clipboard History

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Clipboard history keeps a list of things you copied, so you can paste something from earlier. It is part of the command palette and is **off by default**.

## Read This Before You Turn It On

While it is on, **OmniSpaceWM saves what you copy to files on this Mac**. That includes text, formatted text, web content, images and references to files. It also records which app you copied from, and it reads the text in images so you can search for it.

- The files are in `~/.local/state/omnispacewm`, in `clipboard-history.json` and the folder `clipboard-history-items`.
- Only your macOS account can open them, but OmniSpaceWM does not encrypt them.
- They survive a restart.
- OmniSpaceWM skips items that an app marks as concealed or temporary, as many password managers do. **A password copied from an app that does not mark it will be saved.**

## Turn It On and Use It

1. Open the palette and choose **Clipboard** (Command + 3). With [unified search](command-palette.md#unified-search) on, there are no tabs: assign and use a shortcut for **Command Palette: Clipboard** instead.
2. Click **Enable**.
3. Copy something in any app, then return to this mode to see it.

| Action | How |
| --- | --- |
| Copy an entry again | Select it and press Return, or click it |
| Paste it into the app you came from | Shift + Return, or the row's **Paste** button |
| Paste as plain text | Row menu, **Paste Without Formatting** |
| Keep an entry | Row menu, **Pin** |
| Remove one entry | Row menu, **Delete**. There is no confirmation |
| Remove everything not pinned | In Clipboard mode, click the round button with three dots beside the search field (**Browse modes**), then choose **Clear Unpinned History**. OmniSpaceWM asks first |

Deleted and cleared entries cannot be brought back.

While macOS Secure Input is on, usually because a password field is active, choosing **Paste** only copies the entry. Paste it yourself with Command + V.

## Turn It Off

There is no off switch in Settings. Turning off **Clipboard** under **Available Modes** only hides the mode; copying is still recorded.

**Turning it off does not delete what was already saved.** The files stay, and the entries come back if you turn it on again.

To stop recording:

1. If you want the saved items gone, delete or unpin the pinned ones, then use **Clear Unpinned History**. Do this first, because you cannot clear history while it is off.
2. Open **Settings > Advanced > Edit Settings File…**.
3. In the `clipboard` section, set `historyEnabled = false` and save.

## Limits

These are keys in the `clipboard` section of the settings file.

| Key | Meaning | Default |
| --- | --- | --- |
| `maxItems` | Most entries kept, not counting pinned ones | 200 |
| `maxItemBytes` | Largest single entry | 8 MiB |
| `maxTotalBytes` | Largest total size, including pinned entries | 64 MiB |
| `ignoredTypes` | Extra types of clipboard content to skip | None |

---

**Next:** [Overview](overview.md) · **Related:** [Command Palette](command-palette.md), [Edit the Settings File](settings-file.md) · [All pages](README.md)
