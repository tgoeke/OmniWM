# Record a Problem

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Use this when a fault can be repeated and you want more detail than [`osrec`](osrec.md) gives.

**Starting a new recording deletes the earlier problem recordings.** To keep one, first click **Reveal Folder** under **Settings > Troubleshooting > Saved Diagnostics** and copy it to another folder.

1. Open **Settings > Troubleshooting** and click **Start Recording**. You can also use **Diagnostics > Record a Problem** in the status menu.
2. Make the problem happen once.
3. Click **Stop & Save Recording**. Finder shows the file. A recording stops by itself after ten minutes.

Do not delete `runtime-state.json` while OmniSpaceWM is running. Without it, OmniSpaceWM forgets where your windows were. To delete other saved files, click **Reveal Folder** under **Saved Diagnostics** and move them to the Trash.

## What OmniSpaceWM Keeps

OmniSpaceWM keeps its own records, separate from osrec. **They can contain window titles, which may include document names, web page titles and message subjects.** Read a file before you give it to anyone, and do not attach one to a public report.

| Location | Contents | Window titles |
| --- | --- | --- |
| `~/.local/state/omnispacewm/runtime-state.json` | Saved window positions and other working state | Yes |
| `~/.local/state/omnispacewm/diagnostics/omnispacewm-trace-….log` | A problem recording that you started | Yes |
| `~/.local/state/omnispacewm/diagnostics/omnispacewm-crash-….log` | A crash report. OmniSpaceWM keeps the newest five | Can |
| `~/.local/state/omnispacewm/diagnostics/omnispacewm-performance-….log` | Performance figures from a capture that you started | Not confirmed. Treat it as if it does |

If you turn on clipboard history, what you copy is also saved in the `omnispacewm` state folder. It is off by default.

---

**Next:** [Record Layout Problems with osrec](osrec.md) · **Related:** [Where Files Are](files.md), [Something Is Wrong](help.md) · [All pages](README.md)
