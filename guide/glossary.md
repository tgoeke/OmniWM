# Glossary

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

The words that OmniSpaceWM and these pages use.

| Term | Meaning |
| --- | --- |
| **App group** | A list of apps in `init.luau` that open together |
| **App Rule** | A saved instruction for how OmniSpaceWM treats a certain app or window |
| **Column** | In the Niri layout, one slot on the strip. It can hold several windows |
| **Command palette** | A search box for windows, apps and commands. Control + Option + Space |
| **Container** | A column, a row on a portrait display, or a Dwindle tile |
| **Desktop, or Space** | macOS's own version of a workspace. OmniSpaceWM works best with one per display, and leaves windows on other Spaces alone |
| **Display, or monitor** | One screen, whether built in, external or an iPad used as a screen. OmniSpaceWM uses both words for the same thing |
| **Drawer** | A panel of widgets that slides out from a screen edge |
| **Dwindle** | A layout that fits all windows on the screen by dividing the space again for each new one |
| **Floating window** | A window that sits above the layout and keeps its own size and position. Many dialogs float on their own |
| **Focus** | The focused window receives your typing. OmniSpaceWM draws a colored border around it |
| **Gap** | The empty space between tiled windows |
| **Home display** | The display that a workspace belongs to. Settings calls it **Home Monitor** |
| **Hyper** | Control + Option + Shift + Command held together. You can change the combination |
| **`init.luau`** | An optional script for your own shortcuts and app groups |
| **IPC** | The channel that lets other programs talk to OmniSpaceWM. Off by default |
| **Layout** | The rule that decides where tiled windows go. OmniSpaceWM has two, Niri and Dwindle, and each workspace has its own |
| **Luau** | The language used in OmniSpaceWM's settings and script files |
| **Main, Secondary, Tertiary, Rank 4 to 8** | A display's place in the order of connected displays |
| **Managed window** | Any window that OmniSpaceWM looks after, tiled or floating |
| **Native fullscreen, or macOS fullscreen** | macOS's own fullscreen, which puts the window in a separate Space |
| **Niri** | A layout that places windows in columns on a strip that scrolls. It is the default |
| **OmniShell** | The part of OmniSpaceWM that draws the bar, its panels and other on-screen extras |
| **OmniSpaceWM fullscreen** | The window fills the display but stays in its workspace. Option + Return |
| **OmniWM** | The original app that OmniSpaceWM is based on. It is a separate project |
| **`osctl`** | OmniSpaceWM's command-line tool, included in the app |
| **`osrec`** | A separate program that [records window positions](osrec.md) |
| **Overview** | A view of all your workspaces at once, with a small card for each window. Option + Shift + O |
| **Palette** | A set of colors for OmniSpaceWM's own parts. Not the command palette |
| **Parked window** | A window that OmniSpaceWM has hidden at a display edge |
| **Primary span** | The size along the Niri strip: the width of a column, or the height of a row on a portrait display |
| **Quake terminal** | A terminal that appears over your windows when you press Option + Backtick |
| **Scratchpad** | A numbered slot for floating windows that you can show and hide |
| **Secondary span** | The size across the Niri strip: the height of a window in a column |
| **Secure Input** | A macOS protection for password typing that pauses some shortcuts |
| **`settings.luau`** | The file that holds everything in the Settings window |
| **Stack** | A column with several windows, one above another |
| **Status menu** | OmniSpaceWM's main menu, also called the OmniSpaceWM menu. It is opened from the OmniSpaceWM button on OmniSpaceWM's bar |
| **Strip** | All the columns of a Niri workspace, side by side. It can be wider than the display |
| **Style** | A complete look for the bar, island and drawers |
| **Tab rail** | For windows that share one place as tabs: a strip of markers beside them, or a row of tabs above them |
| **Tile** | The space that one window has in the layout. To tile is to arrange windows without overlap |
| **Tiling window manager** | An app that arranges windows for you |
| **Widget** | One item on the bar, such as the clock |
| **Workspace** | A numbered set of windows that you show or hide together, with an optional name. Each display shows one at a time |
| **Workspace bar** | OmniSpaceWM's strip at the edge of each display, often just "the bar". It shows your workspaces and the apps on them |

---

**Related:** [What OmniSpaceWM Does](what-omnispacewm-does.md), [Keyboard Shortcuts](shortcuts.md) · [All pages](README.md)
