# OmniSpaceWM Does Not Start, or Crashes

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## OmniSpaceWM Will Not Start

| What you see | What to do |
| --- | --- |
| **Conflicting Window Managers Detected** | OmniSpaceWM will not run beside another window manager, including the official OmniWM and a second copy of OmniSpaceWM. Quit the ones it lists. OmniSpaceWM continues by itself when they are gone |
| **Couldn't Identify a Running Process** or **Couldn't Check Running Processes** | OmniSpaceWM retries every second. If the message stays, click **Quit OmniSpaceWM**, restart the Mac and try again |
| The **OmniSpaceWM Permissions** window | Grant the required permissions. See [Permission Problems After an Update](permission-problems.md) |
| Nothing seems to happen | OmniSpaceWM has no Dock icon. Look for the OmniSpaceWM button on its bar at the top of the display, or open it again to show Settings |
| It does not start when you log in | Turn on **Settings > General > Start at Login**. If macOS needs your approval, OmniSpaceWM shows a button that opens Login Items |

## OmniSpaceWM Crashed or Stopped Responding

**If OmniSpaceWM is frozen,** press **Option + Command + Escape**, choose OmniSpaceWM and click **Force Quit**. Opening it again does not help while it is still running.

1. Open OmniSpaceWM again from `~/Applications`. It takes over your windows again and uses its saved record to put them back. That record may not include your last changes.
2. If windows are out of place, [record it](osrec.md#record-a-layout-problem) before you move them.
3. Open **Settings > Troubleshooting**. If OmniSpaceWM saved a crash report, you see **OmniSpaceWM recovered from a crash**, the reason, and buttons to copy or reveal the file. The message can return at each start for as long as that file is in the folder.

After a crash or a forced quit, windows may be left at a screen edge. If reopening OmniSpaceWM does not bring them back, [rescue them](missing-window.md#rescue-windows-without-omnispacewm). Some faults leave no report in OmniSpaceWM's own folder.

---

**Next:** [Record a Problem](record-a-problem.md) · **Related:** [Permission Problems After an Update](permission-problems.md), [Find a Missing Window](missing-window.md) · [All pages](README.md)
