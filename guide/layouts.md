# Choose a Layout

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

A layout is the rule for arranging tiled windows. OmniSpaceWM has two, and each workspace has its own.

## The Two Layouts Compared

| | Niri (Scrolling) | Dwindle (BSP) |
| --- | --- | --- |
| Basic idea | Columns side by side on a strip that scrolls | The display is split again and again. BSP means binary space partitioning |
| When you open a window | A new column appears after the focused one. Other columns keep their width | The focused tile is split in two, so existing windows get smaller |
| Many windows | Some are off screen. You scroll to them | All are on screen, but each is smaller |
| Several windows in one place | A stack or a tabbed column | A group of tabs |
| Sizes | You set the width of each column | You set the ratio of each split |
| Portrait display | Rows that scroll up and down | Splits, as on any display |
| Column shortcuts and trackpad column scrolling | Yes | No |
| Default | Yes, on all nine workspaces | No |

Neither layout is better. These points can help you choose:

- **Niri suits you** when you want windows to keep a comfortable size, and you do not mind that some are out of view.
- **Dwindle suits you** when you have a few windows and want to see all of them at once.

You can use both, on different workspaces.

## Change the Layout

Press Option + Shift + L to switch the current workspace between Niri and Dwindle. The windows rearrange at once. This is saved as the setting for that workspace.

You can also open **Settings > Workspaces**, click the pencil next to a workspace, and choose **Layout**. The **Default** choice follows **Layout Algorithm** at the top of the same page.

## Useful Niri Settings

These are in **Settings > Layouts > Niri**.

| Setting | Default | What it does |
| --- | --- | --- |
| Visible Containers | Off | With fewer columns than this number, columns grow to fill the display |
| Center Focused Column | Never | Keeps the focused column in the middle always, or only when the columns do not all fit |
| Span Mode | Custom, 50% | The width of a new column |
| Single Window | Full Screen | The size of a window that is alone on the workspace |
| Keep Strip Ends on Screen | Off | Leaves no empty space past the first or last column |
| Peripheral Vision | 0% (off) | Keeps a thin strip of the next window visible at the edge of the display, up to 10% of its width. Click the strip to go to that window |
| Shrink Columns to Fit | Off | Adjusts the other visible columns when you resize one |

## Useful Dwindle Commands and Settings

These commands have no default shortcut. Run them from the Command Palette, or assign your own keys.

| Command | What it does |
| --- | --- |
| Toggle Split | Changes the split around the focused window between side by side and top and bottom |
| Swap Split | Exchanges the two halves of that split |
| Move to Root | Moves the focused window up to the first, largest split |
| Preselect Left, Right, Up or Down | Chooses where the next new window goes. **Clear Preselection** cancels it |

In **Settings > Layouts > Dwindle**, **Smart Split** (off by default) chooses the split direction from the position of the active window. **Default Split Ratio** starts at 1.0, which means two equal halves.

---

**Next:** [Use Workspaces](workspaces.md) · **Related:** [Put Windows in a Stack or Tabs](stacks-and-tabs.md), [Use a Portrait Display](portrait-displays.md), [Resize a Window or Fill the Display](resize-and-fullscreen.md) · [All pages](README.md)
