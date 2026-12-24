# omnirec

Records OmniWM window layout, so that a layout problem can be diagnosed after it happened. It never records window titles.
See `DESIGN.md` for how it works.

## Requirements

- macOS 27 or later, and stock Xcode Swift 6.2 or later to build.
- OmniWM 0.9.6 or OmniWM Dev, with IPC on. It is off by default: set `ipcEnabled = true` under `general` in OmniWM's settings.
- No macOS privacy permission. If macOS ever asks for one, decline it and report it.

## Install

```sh
/usr/bin/swift build -c release
mkdir -p ~/.local/bin
cp "$(/usr/bin/swift build -c release --show-bin-path)/omnirec" ~/.local/bin/omnirec.new
mv ~/.local/bin/omnirec.new ~/.local/bin/omnirec
~/.local/bin/omnirec install
~/.local/bin/omnirec status
```

`install` writes `~/Library/LaunchAgents/com.summitcodeworks.omnirec.plist` and starts recording, now and at each login. The agent
runs the executable from wherever it was when you ran `install`, so run the copy in `~/.local/bin`, not the one in the build folder.
It refuses to replace a plist that it did not write.

To update, repeat all the steps. Copying to a new name and then moving it avoids changing the file that is running.

## Use

| Command | Behavior |
| --- | --- |
| `omnirec mark [--source TEXT]` | Run this when something looks wrong. Adds a marker and a snapshot |
| `omnirec doctor [--hours N] [--json]` | Reports anomalies, by default for the last 24 hours |
| `omnirec status` | Shows whether recording works, and if not, what is missing |
| `omnirec run` | Records in the foreground until Ctrl-C. Only one recorder can run at a time |

`mark` works when the recorder or OmniWM is stopped, and says what evidence is missing. `--source` text is stored in the journal
(up to 64 characters), so do not put anything private in it.

| Exit status | Meaning |
| --- | --- |
| `doctor` | 0 no anomalies, 1 anomalies, 2 insufficient data |
| `status` | 0 recording works, 1 it does not |
| Any command | 3 usage or internal error |

The journal is `~/Library/Logs/omnirec/journal.jsonl`, plus one older file, `journal.1.jsonl`. Each is limited to about 4 MiB.
It holds bundle IDs, window numbers, positions, display names and workspace names (`rawName`), and is readable only by you.
Set `OMNIREC_LOG_DIR` to use another folder. The LaunchAgent ignores that variable.

### When OmniWM IPC is unavailable

`status` and `gap` records use fixed codes, never text from OmniWM:

| Code | Meaning |
| --- | --- |
| `omniwm_not_running` | Neither OmniWM nor OmniWM Dev is running |
| `transport_failure` | OmniWM is running but not answering. Check that IPC is on |
| `protocol_mismatch` | The CLI and the app are different builds. Restart OmniWM |
| `unauthorized` | OmniWM rejected the CLI's credentials. Restart OmniWM |
| `timed_out` | The CLI hung and was stopped |
| `invalid_arguments` | This OmniWM does not accept omnirec's queries. This needs a change in omnirec |

The recorder retries by itself, waiting 1 to 30 seconds between attempts.

## Roll back

Keep the old executable before updating (`cp ~/.local/bin/omnirec ~/.local/bin/omnirec.old`). To go back:

```sh
mv ~/.local/bin/omnirec.old ~/.local/bin/omnirec
~/.local/bin/omnirec install
```

## Remove

```sh
~/.local/bin/omnirec uninstall     # stops recording and removes the LaunchAgent; keeps the journal
rm ~/.local/bin/omnirec
rm -r ~/Library/Logs/omnirec       # only if you no longer need the journal
```

## Test

```sh
/usr/bin/swift test
```

The tests use a synthetic `omniwmctl`, temporary folders and a scripted `launchctl`. They do not touch OmniWM, the real journal or the
real LaunchAgents folder. Some of them read the real window list to check that this works, and discard the result.

## License

MIT. See `LICENSE`.
