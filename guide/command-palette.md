# Command Palette

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

The command palette is a search box that opens over whatever you are doing. Use it to find a window, run a command, open an app or look something up.

**Open it:** press Control + Option + Space. You see a search field. Start typing and results appear below it.

**Close it:** press Escape.

## Basic Use

A **mode** is a kind of thing to search. The palette remembers the last mode you used.

| Key | What it does |
| --- | --- |
| Up, Down | Move through the results |
| Control + P, Control + N | Same as Up and Down |
| Return | Use the selected result |
| Shift + Return | Do the alternate action, where there is one |
| Tab, Shift + Tab | Go to the next or previous mode |
| Command + R or Command + Return | Show the selected app or file in Finder |
| Command + K | Show actions for the selected app, in Launcher or [unified search](#unified-search) |
| Escape | Close a file preview, or close the palette |

## The Six Modes

| Mode | Key inside the palette | What you search |
| --- | --- | --- |
| Windows | Command + 1 | Open windows, by title, app, workspace or mark |
| Menu | Command + 2 | Menu commands of the app you were using |
| Clipboard | Command + 3 | Things you copied. Off until you enable it |
| Commands | Command + 4 | Everything OmniSpaceWM can do |
| Launcher | Command + 5 | Apps, saved commands, scripts and command-line tools |
| Files | Command + 6 | Files on this Mac |

You can give any mode its own global shortcut. In **Settings > Keyboard Shortcuts**, look for **Command Palette: Windows** and the five like it. They have no shortcut by default.

## Windows Mode

- Press Return to go to the selected window, wherever it is. If macOS has hidden its app, the row says **App hidden**, and choosing it brings the app back.
- Press Shift + Return to bring a tiled window to you. It lands to the right of the window you were using. If your current workspace is empty, the window moves there.

You can also give a window a **mark**, which is a short name to search for later.

1. Select the window in Windows mode.
2. Press Control + Option + Shift + M.
3. Type a name and choose **Set Mark**.

Press Control + Option + Shift + R to remove a mark. Marks last until the window closes or OmniSpaceWM quits.

## Menu Mode

Menu mode searches the menus of the app that was in front when you opened the palette. Press Return to run the selected menu command. It needs an app in front, so it is unavailable if there is none.

## Commands Mode

Each row shows a command, the layout it works in, and its shortcut. **Unassigned** means the command has no shortcut yet, but you can still run it from here.

Greyed-out commands belong to a layout the current workspace is not using.

## Launcher Mode

Launcher opens apps. If the app is already running, it goes to its most recent window.

Press Command + K on an app to open it, show it in Finder, or copy it, its path, its name or its bundle identifier. You can also hide, quit or restart a running app, except Finder and some system apps. Restart waits up to 30 seconds for the app to quit.

The filters at the top are **All**, **Apps**, **Saved** and **CLI Tools**. CLI tools are programs you run in a terminal.

To save your own command or script, use the **Add** menu, or open **Settings > Launcher**. A saved entry can run in a terminal or in the background. Take care with entries that delete or change files: Return runs the selected entry.

## Files Mode

Type to search with the macOS file index. Before you type, you see recent documents.

| Key | What it does |
| --- | --- |
| Return | Open the file |
| Command + Y | Show or hide the preview |
| Down, then Space | Open Quick Look |

## Unified Search

Unified search looks in several modes at once and puts up to three best matches at the top, called **Top Hits**. It is off by default.

Turn it on with **Settings > Command Palette > Enable Unified Search**. After that:

- Control + Option + Space opens the combined search, with no mode tabs.
- Command + 1, 2 and 3 open a top hit at once. Command + 1 to 6 no longer choose a mode.
- Tab jumps between groups of results.
- **Show all in ...** opens one mode with the same search.

It learns from what you pick. **Clear Pick History** makes it forget the windows, commands and menu items you chose. Launcher keeps its own launch history.

## Command Palette Settings

All are in **Settings > Command Palette**.

| Setting | What it does | Default |
| --- | --- | --- |
| **Show Results on Open** | Show results before you type | Off |
| **Available Modes** | Remove modes you do not want | All on |
| **Enable Unified Search** | Search several modes at once | Off |
| **Searched Modes** | Choose which modes unified search covers, and their order | Windows, Launcher, Commands, Files |

There is no switch for the palette itself. To stop it opening, clear its shortcut in **Settings > Keyboard Shortcuts**.

---

**Next:** [Clipboard History](clipboard-history.md) · **Related:** [Keyboard Shortcuts](shortcuts.md), [Overview](overview.md) · [All pages](README.md)
