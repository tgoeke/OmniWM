# What OmniSpaceWM Does

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

OmniSpaceWM is a window manager. It decides where your windows go and how big they are, so that you do not have to drag them into place.

In normal macOS, windows are loose sheets of paper. Each one stays where you put it, and new ones land on top of old ones. With OmniSpaceWM, windows sit side by side like tiles. This is called **tiling**. When you open a window, OmniSpaceWM finds a place for it. When you close one, the others may move.

You then get around with the keyboard. One shortcut **focuses** the window on the left: its colored border shows where your typing goes. Another shortcut moves the window itself. The mouse still works. You can drag a window by its title bar, or drag its edge to resize it, and the other windows adjust.

## How Scrolling Columns Work

With the default layout, called **Niri**, windows stand in **columns** on a long strip. Your display is a frame that shows part of the strip. Windows past the edge are still open. They come into view when you move to them.

```mermaid
flowchart LR
    A["Window A<br/>(column 1)"]
    subgraph display["What the display shows"]
        B["Window B<br/>(column 2)"]
        subgraph stack["Column 3: a stack"]
            direction TB
            C["Window C"] --- D["Window D"]
        end
    end
    E["Window E<br/>(column 4)"]
    A --- B --- stack --- E
```

Here the display shows columns 2 and 3. Window A is past the left edge, and window E is past the right edge. Column 3 holds two windows, C above D. That is a **stack**.

On a portrait display (taller than it is wide), the strip runs up and down instead. Windows form rows, and you scroll vertically.

There is a second layout, **Dwindle**, where every window stays on screen. See [Choose a Layout](layouts.md).

## How Displays, Workspaces and Windows Belong Together

A **workspace** is a set of windows that you show or hide together. A new setup has nine, numbered 1 to 9. Each one belongs to a display, its **home display**. Each display shows one of its workspaces at a time.

```mermaid
flowchart TD
    main["Main display"] -->|shows now| w1["Workspace 1"]
    main -.->|hidden| w2["Workspace 2"]
    second["Second display"] -->|shows now| w6["Workspace 6"]
    second -.->|hidden| w7["Workspace 7"]
    w1 --> a["Window A"]
    w1 --> b["Window B"]
    w2 --> c["Window C"]
    w6 --> d["Window D"]
    w7 --> e["Window E"]
```

In this example, the main display shows workspace 1, with windows A and B. The second display shows workspace 6, with window D. Windows C and E are open but hidden, because their workspaces are not showing. When you switch to workspace 2, it takes the place of workspace 1, and the second display does not change.

## What Changes from Normal macOS

| Normal macOS | With OmniSpaceWM |
| --- | --- |
| You place and size each window | OmniSpaceWM places and sizes windows. You change the arrangement |
| Windows overlap | Tiles sit side by side. Only floating windows, which you position yourself, overlap |
| You make more room with macOS desktops (Spaces) or Mission Control | You switch between OmniSpaceWM workspaces |
| Option + an arrow key moves the text cursor by a word | Option + an arrow key moves to another window |
| Option + a number types a symbol | Option + a number switches workspace |
| The macOS menu bar is always at the top | With the default bar style, OmniSpaceWM's own bar takes its place and stays on top, even when you point at the top edge. See [The Default Bar Replaces the macOS Menu Bar](workspace-bar.md#the-default-bar-replaces-the-macos-menu-bar) |

The two Option rows matter most in daily typing. While OmniSpaceWM's shortcuts are on, it takes those keys before your app sees them. You can change these shortcuts in **Settings > Keyboard Shortcuts**, or [pause them](pause-and-quit.md#pause-the-shortcuts) for a while.

---

**Next:** [Open OmniSpaceWM for the First Time](first-launch.md) · **Related:** [Glossary](glossary.md), [Choose a Layout](layouts.md), [Use Workspaces](workspaces.md) · [All pages](README.md)
