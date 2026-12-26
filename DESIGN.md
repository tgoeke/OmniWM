# osrec design

Records the window layout of OmniSpaceWM so that layout problems can be diagnosed later.
Swift 6, no third-party dependencies, no network, stock Xcode toolchain. It must not depend on, or copy from, OmniWM (GPL).

`Sources/OmniSpaceRecCore/Models.swift` is the shared contract.

## Names

Everything we named begins with `osrec` or `OmniSpace`. "OmniWM" means only the original project. The recorder's own former
name appears only in `OldRecorder.swift`. `NamingTests` checks this.

Two recorders must never run at once. `install` and `run` refuse while the old login item has a file or is loaded, while this
user runs a process with the old name, and when `launchctl` gives any answer but "found" or "service not found". `uninstall`
needs such a clear answer too, and otherwise keeps the login item. Neither command stops a loaded job that does not run `osrec run`. `run` skips the checks if `OSREC_OSCTL` is set, because the tests then record a stand-in. Nothing of the old recorder is
ever changed: `install` shows the old program's own `uninstall`, or the manual steps if that program is gone. It never suggests
deleting a file that the old recorder did not write.

## Ownership

| Area | Files in `Sources/OmniSpaceRecCore` |
| --- | --- |
| Recorder | `DecodingOmniSpace*`, `OmniSpaceClient*`, `CoreGraphicsSource*`, `SessionConditions*`, `Snapshotter*`, `Recorder*`, `Marker*`, `Status*`, `LaunchAgent*`, `OldRecorder*`, and `Sources/osrec/*` |
| Doctor | `Geometry*`, `AnomalyEvaluator*`, `Journal*`, `DiffCodec*`, `Doctor*` |

## Privacy

Never store or print window titles, document paths, `app.name`, workspace `displayName`, raw `osctl` output or its
stderr. Never read `kCGWindowName`. Error messages use fixed text plus exit codes. The event reader decodes only
`kind`, `channel`, `ok` and `code`, then drops the line.

## Recording

- Run `osctl subscribe windows-changed,layout-changed,active-workspace,display-changed --format ndjson` WITHOUT
  `--reconnect`. Supervise it: on any exit write a `gap`, resolve the CLI again from the running app, and retry with a
  1 to 30 second backoff. Exit 1 (including unauthorized and protocol mismatch) and 2 are retryable. Exit 3 is a bug in
  osrec: log it and use the maximum backoff.
- Find the CLI from the running app: bundle ID `works.summitcode.omnispacewm`, then `Contents/MacOS/osctl`. Never look for the
  original OmniWM. `OSREC_OSCTL` overrides the path, and works without a running app (used by tests). It is refused
  if it leads to `omniwmctl`. `OMNIWM_SOCKET` is passed on to the app's own `osctl`, which adds `.omnispacewm` to it and so
  never reaches the original app. No other child gets it, also not the program in `OSREC_OSCTL`, which may not add that.
- `mark` falls back to the Core Graphics list.
- Windows of the original OmniWM, and those whose owner has no known bundle ID, are left out of every snapshot, whichever
  source lists them. Hosted windows of OmniSpaceWM itself stay.
- Events are hints. Debounce 250 ms, at most one event-driven snapshot per second, plus one every 60 seconds.
- While the evaluator reports `pending`, take a follow-up about every second until it is empty.
- After a suppressed snapshot, look again without waiting for an event, because OmniSpaceWM may send none: when the settle time
  ends after a display or Space change, every 2 seconds during Mission Control, and every 15 seconds while locked or asleep.
- A display change, Space change, display wake, unlock or return to this login session is also a hint, like an OmniSpaceWM event.
- Use only field names that OmniWM 0.9.6 already had. Do not request `externally-claimed` or `--managed`.
- Every child process has a timeout. A hung CLI must never block `mark` or shutdown.

## Journal

`~/Library/Logs/omnispacewm/osrec/journal.jsonl` (`OSREC_LOG_DIR` overrides the folder), folder 0700, file 0600, rotated at 4 MiB
to `journal.1.jsonl`. Writers take an advisory lock on a separate lock file, so rotation is safe with several writers.
A record is one complete line. Readers skip a truncated or unknown line and count it.

The parent, `~/Library/Logs/omnispacewm`, is shared with our other tools. It is created if missing. It must be a real folder
owned by the user, not a symbolic link. Its permissions are never changed, and it is never removed.

`schema` is the version of the recording format, now 2. Version 1 had other field names and codes for the app. Lines of any
other version are skipped, counted separately in `status` and in the notes of `doctor`, and left as they are. A folder with
a version 1 record is never written to, because rotation would replace the older file. This is checked at the start, at
each rotation, and whenever the journal has changed since this writer's last append. The shared folder itself and the
old recorder's own folder are refused by their paths, before they are opened.

Full snapshots are written at start, after a gap, at a mark, every 30 minutes, and first in a rotated file. Everything
else is a `diff` against the previous state, and an unchanged observation is an empty diff. A marker from another
process must not corrupt the recorder's diff chain: replay treats a full snapshot as a new base, so the recorder must
write a full snapshot next whenever the file grew by someone else's write.

## Evaluation

One pure, deterministic `AnomalyEvaluator` is used live by `run` and offline by `doctor`:

    public struct AnomalyEvaluator { public init(); public mutating func evaluate(_ snapshot: Snapshot) -> Evaluation; public mutating func reset() }

- Time comes only from the snapshots. An anomaly is confirmed after at least 3 seconds of continuous observation. If two
  snapshots are more than 3.5 seconds apart, pending state is cleared, because the time between them was not observed.
- Suppress and clear pending when: locked, displays asleep, Mission Control showing, under 5 seconds since a display
  change, or under 2 seconds since a Space change.
- Skip hosted windows, native fullscreen, hidden apps, and unknown `hiddenReason` values.
- `leaked`: hiddenReason `workspace-inactive` or `scratchpad`, Core Graphics says on screen, and the window overlaps some
  display's VISIBLE frame by more than 2 points in both dimensions. (Parking is relative to the visible frame.)
  This also covers a window with no hiddenReason that is not visible and whose workspace is not visible, which extends the
  spec's definition: OmniSpaceWM sets the reason only when it hides a window, so one that it failed to hide has none. Such a
  window is inconclusive if it is absent from the Core Graphics list.
- `stranded`: `isVisible`, yet no display's full frame is overlapped by more than 2 points in both dimensions.
- `wrong_display`: `isVisible`, tiled, and another display holds more than half of its area. A window mostly on no
  display is not `wrong_display`.
- `missing`: absent from the FULL Core Graphics list while OmniSpaceWM says `isVisible`.
- `uncovered_display`: a display with no active workspace.
- `misplaced` is not implemented: the frame that `osctl` reports is the live window-server frame, not its intended one. The report says so.
- `tab-inactive` and `layout-transient` are normal. Not visible with no hiddenReason on a visible workspace is inconclusive.

## Exit status of `doctor`

0 no anomalies, 1 anomalies, 2 insufficient data (nothing could be evaluated), 3 usage or internal error.
