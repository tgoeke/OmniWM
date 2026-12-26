# Control OmniSpaceWM from Terminal

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

`osctl` is a small program inside the app. It lets Terminal, or a script, talk to the running OmniSpaceWM. It never talks to the official OmniWM, whose command is `omniwmctl`.

## Turn It On

While IPC is on, any program running under your account can control OmniSpaceWM and read window titles. Turn it off if you do not use it.

1. Open **Settings > Advanced**.
2. Turn on **Enable IPC**. IPC lets other programs talk to OmniSpaceWM. It is off by default.
3. Click **Install CLI to PATH…** and confirm. OmniSpaceWM adds a link to the tool, usually in `~/.local/bin`, and tells you if Terminal cannot find that folder yet.
4. Open a new Terminal window and run `osctl ping`. You see `pong`.

Without step 3, or if Terminal says **command not found**, use the full path:

```sh
"$HOME/Applications/OmniSpaceWM.app/Contents/MacOS/osctl" ping
```

## Useful Commands

| Command | What it does |
| --- | --- |
| `osctl version --json` | Shows which build is running, including its `gitHash` |
| `osctl query displays --fields name,is-main,uuid --format json` | Lists your displays, with their names and identifiers. `is-main` is the main display of macOS, which can differ from the **Main** role |
| `osctl query workspaces --fields raw-name,display-name,display,window-counts` | Lists workspaces, where they are and how many windows each has |
| `osctl query windows --workspace 1 --fields app,mode,is-visible` | Lists the windows on workspace 1 without their titles |
| `osctl query focused-window` | Describes the window that you are using. In Terminal, that is Terminal itself |
| `osctl command switch-workspace 3` | Goes to workspace 3 |
| `osctl command move-to-workspace 3` | Sends the focused window to workspace 3. Typed in Terminal, this moves the Terminal window |
| `osctl command toggle-overview` | Opens or closes Overview |
| `osctl command open-settings` | Opens Settings |
| `osctl command rescue-offscreen-windows` | Brings floating windows back onto their displays. It does not affect tiled windows |
| `osctl workspace rename 3 "Example"` | Changes the name shown for workspace 3. Use `""` to go back to the number |
| `osctl query rules` | Lists your saved app rules |
| `osctl rule apply --window ID` | Applies your rules to one open window now. This can move it. Put the window's real ID in place of `ID` |
| `osctl shell theme nord` | Switches the palette. Use `native` for Follow macOS |
| `osctl help` | Lists everything. Works even when IPC is off |

To find a window's ID, run `osctl query windows --fields id,app`. IDs change each time OmniSpaceWM restarts.

Queries print JSON, a structured text format, unless you add `--format table`. A plain `query windows` prints window titles, which can be private. Leave them out with `--fields` before you share the output. `query rules` can show a title too, if a rule matches one.

## If a Command Fails

| Exit code | Meaning | Try |
| --- | --- | --- |
| 1 | OmniSpaceWM refused the command | Read the message. While Overview is open, almost every command is ignored |
| 2 | The tool could not reach OmniSpaceWM | Check that the app is running and that **Enable IPC** is on |
| 3 | The command was typed wrongly | Check it against `osctl help` |
| 4 | An internal error | Try again, then record the problem |

To see the code of the last command, run `echo $?`.

## External Claims

**External Claims** lets another trusted program on this Mac ask OmniSpaceWM to leave certain displays or windows alone until it gives them back. It is off by default under **Settings > Advanced**, and you should leave it off unless a tool that you use asks for it.

---

**Next:** [Where Files Are](files.md) · **Related:** [Change Settings](settings.md), [Add Your Own Script](init-script.md), [Record Layout Problems with osrec](osrec.md) · [All pages](README.md)
