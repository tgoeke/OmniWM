# Record Layout Problems with osrec

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

**`osrec`** is a small separate program that records where windows are, so that a layout problem can be examined after it has gone. It runs in the background from each login and never moves a window. It has passed its own tests, but has never been used with a running OmniSpaceWM. It does not record the official OmniWM.

## Install osrec

1. osrec needs IPC. While IPC is on, any program running under your account can control OmniSpaceWM and read window titles. If you accept that, turn on **Enable IPC** in **Settings > Advanced**, or under **Advanced** in the status menu. Turn it off again if you stop using osrec.
2. Get the source:

   ```sh
   git clone --branch osrec --single-branch https://github.com/tgoeke/OmniSpaceWM.git osrec
   cd osrec
   ```

3. In that folder, run the commands under [Install](https://github.com/tgoeke/OmniSpaceWM/blob/osrec/README.md#install) in its README. They need Xcode.

## Record a Layout Problem

The shortcut works only if you installed the [app group script](app-groups.md) and OmniSpaceWM is running.

1. When something looks wrong, and before you fix it, press **Control + Option + Shift + W**.
2. The notice **Layout problem recorded** appears, even if some evidence is missing. So [check the recorder](#check-that-it-is-recording) once before you rely on it.
3. Carry on working. You can look at the report later.

You can do the same in Terminal, which tells you what is missing:

```sh
~/.local/bin/osrec mark
```

If the notice says **Recorder unavailable: osrec is not installed**, the program is missing from `~/.local/bin`.

## Check That It Is Recording

```sh
~/.local/bin/osrec status
```

You see whether the recorder is running, whether it can reach OmniSpaceWM, and how old the last observation is. If OmniSpaceWM's IPC is unavailable, the reason is in brackets:

| Reason | What to do |
| --- | --- |
| `app_not_running` | Start OmniSpaceWM |
| `transport_failure` | Turn on IPC |
| `protocol_mismatch` or `unauthorized` | Restart OmniSpaceWM |
| `timed_out` | Wait. The recorder tries again by itself |
| `cli_cannot_start` | There is no working `osctl` in the app. [Build the app](https://github.com/tgoeke/OmniSpaceWM/blob/main/README.md#build-the-app) again |
| `invalid_arguments` | osrec does not match this OmniSpaceWM build and needs a change |

## Read the Report

```sh
~/.local/bin/osrec doctor
```

This covers the last 24 hours. Add `--hours 2` for a different period. The first line says **no anomalies**, **anomalies found** or **insufficient data**. Insufficient data does not mean that all is well. It means that there was nothing to judge.

| Anomaly | Meaning |
| --- | --- |
| `leaked` | A window that should be hidden is showing |
| `stranded` | A window that should be visible is off every display |
| `missing` | OmniSpaceWM says a window is visible, but macOS does not list it |
| `wrong_display` | Most of a tiled window is on a different display from the one it belongs to |
| `uncovered_display` | A display has no active workspace |

A problem must last at least three seconds to count. osrec does not judge windows while the screen is locked, during Mission Control, or just after a display change. It cannot tell whether a window is in the wrong tile on the right display.

## What It Stores

- **Recorded:** app identifiers such as `com.apple.Safari`, process and window numbers, window positions, display names and identifiers, workspace names from your settings, and times. If you run `mark --source "a label"`, the first 64 characters of your label too.
- **Never recorded:** window titles, document names, what you type, and the clipboard.
- **Where:** `~/Library/Logs/omnispacewm/osrec`, readable only by your account. There are at most two journal files of about 4 MiB each, and the oldest is replaced. Small lock files sit beside them. Read a journal before you share it.
- **Network:** osrec sends nothing anywhere. It needs no macOS permission. If macOS asks for one, decline it.

## Remove osrec

This stops recording and removes the program. If it reports an error, stop here.

```sh
~/.local/bin/osrec uninstall && rm ~/.local/bin/osrec
```

Your records stay. To delete them too, move the folder `~/Library/Logs/omnispacewm/osrec` to the Trash.

---

**Related:** [Open a Group of Apps](app-groups.md), [Record a Problem](record-a-problem.md), [Control OmniSpaceWM from Terminal](command-line.md) · [All pages](README.md)
