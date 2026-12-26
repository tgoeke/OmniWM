--!strict
-- OmniSpaceWM script: app groups, native fullscreen return and the recorder hotkey.
-- See README.md for deployment and editing. Edit sections 1 and 2; the rest is machinery.

local wm = omniwm

type App = { name: string, bundleId: string }
type Group = { name: string, chord: string?, apps: { App } }

---------------------------------------------------------------------------------------------------
-- 1. Groups: apps that open together, on the workspace you are using. Empty until you add one.
--    name      shown in the command palette as "Open Group: <name>" and in notices
--    chord     optional shortcut
--    apps      opened in this order; an app that already has a window is left alone
--
--    A group looks like this:
--        {
--            name = "Example",
--            chord = "Control+Option+Shift+E",
--            apps = {
--                { name = "TextEdit", bundleId = "com.apple.TextEdit" },
--                { name = "Calculator", bundleId = "com.apple.calculator" },
--            },
--        },
---------------------------------------------------------------------------------------------------
local groups: { Group } = {
}

---------------------------------------------------------------------------------------------------
-- 2. Other settings
---------------------------------------------------------------------------------------------------
local RECORDER_CHORD = "Control+Option+Shift+W"
local RECORDER_COMMAND = 'exec "$HOME/.local/bin/osrec" mark --source hotkey'
local DEADLINE_SECONDS = 30 -- stop waiting for windows this long after the last launch; at least 30, OmniSpaceWM's launch limit
local LAUNCH_SECONDS = 3 -- open the next app after this long, even if the last launch has not reported back
local SETTLE_SECONDS = 2 -- quiet time after a window opens before it may be moved; at least 1

---------------------------------------------------------------------------------------------------
-- Group opening. Tables keyed by app use the bundle ID.
---------------------------------------------------------------------------------------------------
type Stray = { id: string, from: string }
type Run = {
    group: Group,
    apps: { App }, -- the ones this run opens
    home: string?, -- the workspace where the group was started
    watched: { [string]: boolean }, -- apps whose new windows belong to this run
    waiting: { [string]: boolean }, -- apps without a tiled window yet; a floating one may be a splash screen
    appeared: { [string]: boolean }, -- apps that have opened any window
    confirmed: { [string]: boolean }, -- launches that macOS reported as done
    failed: { string }, -- names of apps that could not open
    strays: { Stray }, -- windows that opened on another workspace, and where
    expires: number,
    deadline: ConfigTimer?,
    settle: ConfigTimer?,
}
local active: Run? = nil

local function completeWindows(ctx: ConfigLookups): { read [number]: ConfigWindowRow }?
    if ctx.truncated and ctx.truncated.windows then
        return nil
    end
    return ctx.windows
end

local function openApps(windows: { read [number]: ConfigWindowRow }, tiledOnly: boolean?): { [string]: boolean }
    local open: { [string]: boolean } = {}
    for _, window in windows do
        if window.bundleId and not (tiledOnly and window.floating) then
            open[window.bundleId] = true
        end
    end
    return open
end

-- OmniSpaceWM does not tell the script that it refused a launch, so a silent one may still be under way.
-- A second press must not repeat it. Apps that show only floating windows do not hold up a press.
local function stillOpening(run: Run, open: { [string]: boolean }): boolean
    if os.time() > run.expires then
        return false
    end
    for id in run.waiting do
        if not open[id] then
            return true
        end
    end
    return #run.strays > 0
end

local function stop(run: Run)
    active = nil
    if run.deadline then
        run.deadline.cancel()
    end
    if run.settle then
        run.settle.cancel()
    end
end

-- Moves strays to the workspace where the group was started, and returns whether any were left to
-- move. Focus stays where the owner is. A window that is gone, in native fullscreen, or no longer
-- where it opened is left alone. A refused move stops the ones queued after it, so each attempt
-- starts with a different window.
local function sendHome(run: Run, ctx: ConfigLookups): boolean
    local home = run.home
    if not home then
        return false
    end
    local rows: { [string]: ConfigWindowRow } = {}
    for _, window in ctx.windows or {} do
        rows[window.id] = window
    end
    local remaining: { Stray } = {}
    for _, stray in run.strays do
        local row = rows[stray.id]
        if row and row.workspace == stray.from and row.fullscreen ~= "native" then
            table.insert(remaining, stray)
        end
    end
    for _, stray in remaining do
        wm.dispatch("window", "move-to-workspace", stray.id, home)
    end
    local first = table.remove(remaining, 1)
    if first then
        table.insert(remaining, first)
    end
    run.strays = remaining
    return first ~= nil
end

local function finish(run: Run, ctx: ConfigContext)
    if active ~= run then
        return
    end
    stop(run)

    local open = openApps(ctx.windows or {})
    local problems: { string } = {}
    for _, app in run.apps do
        local id = app.bundleId
        if run.waiting[id] and not run.appeared[id] and not open[id] then
            local confirmed = run.confirmed[id]
            table.insert(problems, if confirmed then `no window yet from {app.name}` else `{app.name} did not open`)
        end
    end
    for _, name in run.failed do
        table.insert(problems, `could not open {name}`)
    end
    if #problems > 0 then
        wm.notify(`{run.group.name}: {table.concat(problems, ", ")}`)
    end
    sendHome(run, ctx)
end

-- Starts or extends the quiet period. Moving a window only after it lets the app finish taking
-- focus first; an app that takes focus after its window moved would pull the owner along.
local function settle(run: Run)
    if run.settle and run.settle.rearm(SETTLE_SECONDS) then
        return
    end
    run.settle = wm.timer({ afterSeconds = SETTLE_SECONDS }, function(ctx: ConfigContext)
        if active ~= run then
            return
        end
        -- Once an app has a tiled window, the windows it opens from now on are the owner's own.
        local tiled = openApps(ctx.windows or {}, true)
        for id in table.clone(run.watched) do
            if tiled[id] or not run.waiting[id] then
                run.waiting[id] = nil
                run.watched[id] = nil
            end
        end
        if sendHome(run, ctx) then
            settle(run)
        elseif not next(run.waiting) then
            finish(run, ctx)
        end
    end, { reads = { "windows" } })
end

-- One app at a time through /usr/bin/open. omniwm.openApp would abandon the rest of the group
-- when one app is not installed, and does not report launch failures to the script. With -g the
-- app opens without coming to the front, so it does not pull the owner to its workspace.
local function launchFrom(run: Run, queue: { App }, index: number)
    local app = queue[index]
    if not app then
        return
    end
    -- An accepted launch reports back within the deadline, so none is under way when the run ends.
    run.expires = os.time() + DEADLINE_SECONDS + 5
    if run.deadline then
        run.deadline.rearm(DEADLINE_SECONDS)
    end

    -- OmniSpaceWM never calls back for a launch it refuses, such as while Overview is open. The timer
    -- comes first because a refusal stops the rest of this callback, but not a timer it created.
    local advanced = false
    local function advance()
        if not advanced and active == run then
            advanced = true
            launchFrom(run, queue, index + 1)
        end
    end
    local watchdog = wm.timer({ afterSeconds = LAUNCH_SECONDS }, advance)
    wm.launch({ "/usr/bin/open", "-g", "-b", app.bundleId }, function(result: ConfigLaunchResult)
        if active ~= run then
            return
        end
        watchdog.cancel()
        if result.status == "exited" and result.code == 0 then
            run.confirmed[app.bundleId] = true
        elseif run.waiting[app.bundleId] and not run.appeared[app.bundleId] then
            run.waiting[app.bundleId] = nil
            table.insert(run.failed, app.name)
            settle(run)
        end
        advance()
    end)
end

local function openGroup(group: Group): ConfigFunction
    return function(ctx: ConfigContext)
        local windows = completeWindows(ctx)
        if not windows then
            wm.notify(`{group.name}: window list incomplete; nothing opened`)
            return
        end

        local open = openApps(windows)
        local previous = active
        if previous and stillOpening(previous, open) then
            wm.notify(`{previous.group.name} is still opening`)
            return
        end
        local waiting: { [string]: boolean } = {}
        local queue: { App } = {}
        for _, app in group.apps do
            if not open[app.bundleId] and not waiting[app.bundleId] then
                waiting[app.bundleId] = true
                table.insert(queue, app)
            end
        end
        if #queue == 0 then
            wm.notify(`{group.name} is already open`)
            return
        end

        if previous then
            stop(previous)
        end
        local run: Run = {
            group = group,
            apps = queue,
            home = ctx.workspace,
            watched = table.clone(waiting),
            waiting = waiting,
            appeared = {},
            confirmed = {},
            failed = {},
            strays = {},
            expires = 0,
            deadline = nil,
            settle = nil,
        }
        run.deadline = wm.timer({ afterSeconds = DEADLINE_SECONDS }, function(late: ConfigContext)
            finish(run, late)
        end, { reads = { "windows" } })
        active = run
        launchFrom(run, queue, 1)
    end
end

wm.on("window.open", function(e: ConfigWindowEdge)
    local run = active
    local id = e.bundleId
    if not run or not id or not run.watched[id] then
        return
    end
    run.appeared[id] = true
    if e.workspaceName and e.workspaceName ~= run.home then
        table.insert(run.strays, { id = e.id, from = e.workspaceName })
    end
    settle(run)
end)

for _, group in groups do
    local open = openGroup(group)
    wm.command("Open Group: " .. group.name, open, { reads = { "windows" } })
    if group.chord then
        wm.keymap.set(group.chord, open, { reads = { "windows" }, label = "Open Group: " .. group.name })
    end
end

---------------------------------------------------------------------------------------------------
-- Native fullscreen: switching to a workspace goes to its fullscreen window, not the placeholder
---------------------------------------------------------------------------------------------------
wm.on("workspace.active", function(e: ConfigWorkspaceEvent)
    local target = e.focusTarget
    if target and target.nativeFullscreen and e.id then
        wm.dispatch("window", "focus", target.id, { targetOf = e.id, nativeFullscreen = true })
    end
end, { reads = { "focusTarget" } })

---------------------------------------------------------------------------------------------------
-- Layout recorder: the shell expands $HOME, and exits 127 when osrec is absent
---------------------------------------------------------------------------------------------------
wm.keymap.set(RECORDER_CHORD, function()
    wm.launch({ "/bin/sh", "-c", RECORDER_COMMAND }, function(result: ConfigLaunchResult)
        if result.status == "exited" and result.code == 0 then
            wm.notify("Layout problem recorded")
        elseif result.status == "exited" and result.code == 127 then
            wm.notify("Recorder unavailable: osrec is not installed")
        else
            wm.notify(`Recorder failed: {result.status} {result.code or ""}`)
        end
    end)
end, { label = "Record Layout Problem" })
