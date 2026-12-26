# macOS Desktops and Fullscreen

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

## Keep One macOS Desktop per Display

macOS has its own desktops, also called **Spaces**. You see them along the top of Mission Control. They are separate from OmniSpaceWM workspaces.

Use one macOS desktop on each display and use OmniSpaceWM workspaces for everything else. OmniSpaceWM works only with the desktop that is showing. It leaves windows on other macOS desktops alone until you switch to them.

Removing an extra desktop in Mission Control moves its windows to another desktop. It does not close them.

## A macOS Setting That Must Be On

OmniSpaceWM needs **Displays have separate Spaces**. It is in **System Settings > Desktop & Dock**, under **Mission Control**. While it is off, OmniSpaceWM shows a warning and does not manage windows. macOS applies a change only after you log out, so save your work first.

## While a Window Is in Native Fullscreen

Native fullscreen is macOS's own, which you start with the green button of a window. OmniSpaceWM also has [its own fullscreen](resize-and-fullscreen.md#two-kinds-of-fullscreen).

OmniSpaceWM keeps the window's place in the layout with a **placeholder**. This is a panel with the window's name and the words **In macOS Full Screen**. You see it when you return to the regular desktop on that display.

- Click the placeholder to go back to the fullscreen window.
- You can move or resize the placeholder like a window. The real window takes that place when it leaves fullscreen.
- Other displays keep working.

When you switch to a workspace whose window is in native fullscreen, OmniSpaceWM normally selects the placeholder. The optional [app group script](app-groups.md) goes to the fullscreen window instead, if OmniSpaceWM selected that window.

---

**Next:** [Thin Lines at the Screen Edges](hidden-windows.md) · **Related:** [Resize a Window or Fill the Display](resize-and-fullscreen.md), [Use Workspaces](workspaces.md) · [All pages](README.md)
