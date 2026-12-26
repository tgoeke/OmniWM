# Keyboard Shortcuts

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

Look up a shortcut here, or press Control + Option + Space, then Command + 4, and type what you want to do.

These are the built-in shortcuts. The [setup you chose](choose-a-setup.md#the-welcome-window) can change or clear them, and **Skip Setup** keeps what you had. **Settings > Keyboard Shortcuts** shows what you have now.

"None" means that the command exists but has no shortcut until you assign one. Settings shows these as **Unassigned**. Backtick is the `` ` `` key, above Tab on a US keyboard.

**Keyboards without Home, End, Page Up and Page Down:** on a MacBook keyboard, hold Fn and press Left Arrow for Home, Right Arrow for End, Up Arrow for Page Up and Down Arrow for Page Down.

The **Layout** column says where a command works:

- **Both:** in any workspace. Settings calls this **Shared**.
- **Niri** or **Dwindle:** only when the current workspace uses that layout. Otherwise nothing happens.

This page groups commands by purpose. Settings uses the groups **Workspace**, **Focus**, **Move Window**, **Monitor**, **Layout**, **Container and Column**, **Command Palette** and **Overview**, so search there by name. A **container** is a Niri column or row, or a Dwindle tile.

## The Ones to Learn First

| Shortcut | What it does |
| --- | --- |
| Option + Arrow keys | Focus a window |
| Option + Shift + Arrow keys | Move a window |
| Option + 1 to 9 | Switch to a workspace |
| Option + Shift + 1 to 9 | Send a window to a workspace |
| Option + Return | OmniSpaceWM fullscreen |
| Option + Command + Z | Undo a layout change |
| Control + Option + Space | Open the Command Palette, where you can find everything else |

## Focus a Window

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Focus Left | Option + Left Arrow | Both |
| Focus Right | Option + Right Arrow | Both |
| Focus Up | Option + Up Arrow | Both |
| Focus Down | Option + Down Arrow | Both |
| Focus Previously Focused Window | Option + Tab | Both |
| Focus First Column | Option + Home | Niri |
| Focus Last Column | Option + End | Niri |
| Focus Column 1 to 9 | Control + Option + 1 to 9 | Niri |
| Focus Window 1 to 9 in Column | None | Niri |
| Focus First Window in Column | None | Niri |
| Focus Last Window in Column | None | Niri |
| Focus Next Window (Wrap) | None | Both |
| Focus Previous Window (Wrap) | None | Both |
| Focus Window or Workspace Down | None | Niri |
| Focus Window or Workspace Up | None | Niri |
| Traverse Backward | None | Niri |
| Traverse Forward | None | Niri |
| Toggle Floating/Tiled Focus | None | Both |

## Move a Window or a Column

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Move Left | Option + Shift + Left Arrow | Both |
| Move Right | Option + Shift + Right Arrow | Both |
| Move Up | Option + Shift + Up Arrow | Both |
| Move Down | Option + Shift + Down Arrow | Both |
| Move Container Left | Control + Option + Shift + Left Arrow | Both |
| Move Container Right | Control + Option + Shift + Right Arrow | Both |
| Move Container Up | None | Dwindle |
| Move Container Down | None | Dwindle |
| Move Focused Column to First Position | Control + Option + Home | Niri |
| Move Focused Column to Last Position | Control + Option + End | Niri |
| Move Focused Column to Position 1 to 9 | None | Niri |
| Move Window to Next Position | None | Both |
| Move Window to Previous Position | None | Both |
| Move Window Down or to Workspace Down | None | Niri |
| Move Window Up or to Workspace Up | None | Niri |
| Pull Top Window from Next Column into Focused Column | None | Niri |
| Push Bottom Window from Focused Column into New Column | None | Niri |
| Undo | Option + Command + Z | Both |
| Redo | Option + Shift + Command + Z | Both |

**Undo** and **Redo** are not in **Settings > Keyboard Shortcuts**. See [Undo a Layout Change](choose-and-move-windows.md#undo-a-layout-change).

## Resize and Arrange

In Niri, **primary span** is the size along the strip and **secondary span** the size across it. On a landscape display, these are width and height.

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Cycle Size Forward | Option + Period | Both |
| Cycle Size Backward | Option + Comma | Both |
| Balance Sizes | Option + Shift + B | Both |
| Shrink Container Primary Span | Option + Minus | Niri |
| Grow Container Primary Span | Option + Equals | Niri |
| Shrink Window Secondary Span | Option + Shift + Minus | Niri |
| Grow Window Secondary Span | Option + Shift + Equals | Niri |
| Toggle Container Full Primary Span | Option + Shift + F | Niri |
| Expand Container to Available Primary Span | Control + Option + F | Niri |
| Reset Window Secondary Span | Control + Option + R | Niri |
| Shrink Window Primary Span | None | Niri |
| Grow Window Primary Span | None | Niri |
| Cycle Window Primary Span Forward | None | Niri |
| Cycle Window Primary Span Backward | None | Niri |
| Cycle Window Secondary Span Forward | None | Niri |
| Cycle Window Secondary Span Backward | None | Niri |
| Grow Horizontally | None | Dwindle |
| Grow Vertically | None | Dwindle |
| Shrink Horizontally | None | Dwindle |
| Shrink Vertically | None | Dwindle |
| Grow Focused Window | None | Dwindle |
| Shrink Focused Window | None | Dwindle |
| Resize Left, Right, Up, Down (four commands) | None | Dwindle |

## Layout, Tabs and Position on Screen

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Toggle Workspace Layout | Option + Shift + L | Both |
| Toggle Tabbed Mode for Focused Column | Option + T | Niri |
| Center Focused Column | None | Niri |
| Align Focused Column Left | None | Niri |
| Align Focused Column Right | None | Niri |
| Center Visible Columns | None | Niri |
| Center Focused Column: Never, Always, On Overflow (three commands) | None | Both |
| Set Visible Containers to Off, or to 1 to 5 | None | Both |
| Toggle Split | None | Dwindle |
| Swap Split | None | Dwindle |
| Move to Root | None | Dwindle |
| Preselect Left, Right, Up, Down (four commands) | None | Dwindle |
| Clear Preselection | None | Dwindle |

The **Center Focused Column:** and **Set Visible Containers** commands change the saved Niri setting, not only the current workspace.

## Fullscreen, Floating, Scratchpads and Closing

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Toggle OmniSpaceWM Fullscreen | Option + Return | Both |
| Toggle Native Fullscreen | None | Both |
| Toggle Focused Window Floating | None | Both |
| Raise All Floating Windows | Option + Shift + R | Both |
| Rescue Off-Screen Floating Windows | None | Both |
| Toggle Scratchpad 1 to 10 | None | Both |
| Toggle Scratchpad 1 to 10 Assignment for Focused Window | None | Both |
| Close Focused Window | None | Both |

## Workspaces

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Switch to Workspace 1 to 9 | Option + 1 to 9 | Both |
| Move Focused Window to Workspace 1 to 9 | Option + Shift + 1 to 9 | Both |
| Switch to Last Active Workspace | Control + Option + Tab | Both |
| Move Focused Window to Workspace Up | Control + Option + Shift + Up Arrow | Both |
| Move Focused Window to Workspace Down | Control + Option + Shift + Down Arrow | Both |
| Move Focused Column to Workspace Up | Control + Option + Shift + Page Up | Niri |
| Move Focused Column to Workspace Down | Control + Option + Shift + Page Down | Niri |
| Move Focused Column to Workspace 1 to 9 | None | Niri |
| Switch to Next Workspace | None | Both |
| Switch to Previous Workspace | None | Both |
| Switch to Workspace Slot 1 to 9 | None | Both |
| Move Focused Window to Workspace Slot 1 to 9 | None | Both |

A [slot](workspaces.md#slot-shortcuts) is a position on this display. "Up" means the previous workspace on the display, and "Down" means the next. For workspaces 10 and above, the switch, move and move-column commands appear when the workspace exists, without shortcuts.

## Displays

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Focus Next Monitor in Order | Control + Command + Tab | Both |
| Focus Previous Monitor in Order | None | Both |
| Focus Last Active Monitor | Control + Command + Backtick | Both |
| Move Focused Window to Monitor on Left / on Right / Above / Below | None | Both |
| Move Workspace to Monitor on Left / on Right / Above / Below | None | Both |

## Open OmniSpaceWM Tools

| Command | Default shortcut | Layout |
| --- | --- | --- |
| Toggle Command Palette | Control + Option + Space | Both |
| Command Palette: Windows, Menu, Clipboard, Commands, Launcher, Files (six commands) | None | Both |
| Open Menu Anywhere | Control + Option + M | Both |
| Toggle Overview | Option + Shift + O | Both |
| Toggle Quake Terminal | Option + Backtick | Both |
| Toggle Workspace Bar | None | Both |
| Toggle Hidden Icons Panel | None | Both |
| Toggle System Stats | None | Both |
| Toggle Dim Inactive Windows | None | Both |
| Set Mark on Focused Window | None | Both |
| Remove Mark from Focused Window | None | Both |
| Open Settings | None | Both |
| Open Community | None | Both |
| Open OmniShell Example | None | Both |
| New OmniShell Example Window | None | Both |

The list in Settings also grows with your setup. It adds a command for each shell drawer or widget that can open, and for each app you save in the Launcher. These start without shortcuts.

## Sound and Media

These work in both layouts and have no default shortcut: **Volume Up**, **Volume Down**, **Mute or Unmute Volume**, **Play or Pause Media**, **Next Track** and **Previous Track**.

## Keyboard Modes

| Command | Default shortcut | What it does |
| --- | --- | --- |
| Pause or Resume Shortcuts | None | Gives OmniSpaceWM's shortcuts back to your apps until you resume |
| Begin Prefix | None | The next single key runs a command |
| Enter or Leave Window Mode | None | Single keys run commands until you leave |
| Leave Keyboard Mode | None | Returns to normal |

- **Prefix and Window Mode** start only after you give at least one command a **Mode Key** in **Settings > Keyboard Shortcuts**. Press Escape to leave them.
- **During a pause,** your shortcuts for **Pause or Resume Shortcuts** and **Leave Keyboard Mode** still work, and so does **Resume Shortcuts** in the status menu.

**Pause or Resume Shortcuts** is worth a shortcut if you use remote desktops or virtual machines, because their shortcuts often clash with OmniSpaceWM's.

## Inside the Command Palette and Overview

These tools have keys of their own, which work only while they are open. See [Command Palette](command-palette.md#basic-use) and [Overview](overview.md#find-a-window). You can change them in Settings.

## Keys That Are Not in This List

- **Quake terminal:** its tabs and panes have their own keys, which come from the Ghostty terminal and a few defaults of OmniSpaceWM. See [Quake Terminal](quake-terminal.md).
- **Window switcher:** off by default. When you turn it on, it takes over Command + Tab for the active workspace and Option + Tab for all workspaces. Option + Tab is also **Focus Previously Focused Window**, so decide which one you want.
- **Command Palette only:** **Consume or Expel Window Left** and **Right** (Niri), **Rename Workspace** and **Welcome to OmniSpaceWM** cannot have a shortcut. Scripts can use the first two as well.

---

**Next:** [Change a Shortcut](change-a-shortcut.md) · **Related:** [Command Palette](command-palette.md), [A Shortcut Does Nothing](shortcut-problems.md) · [All pages](README.md)
