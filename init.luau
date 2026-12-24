--!strict
-- OmniWM script for the desk workflow. See README.md for deployment and editing.
-- Loads on release 0.9.6 and on the fork. Edit sections 1 to 3; the rest is machinery.

local wm = omniwm

type App = { bundleId: string, workspace: number, span: number? }
type Group = { name: string, chord: string?, finish: number, apps: { string } }

---------------------------------------------------------------------------------------------------
-- 1. Applications: one row per app, and the only place a bundle ID appears.
--    workspace  where the app's first window opens; later windows open where you are working
--    span       optional starting column width, 0.05 to 1.0, for every new window of the app
---------------------------------------------------------------------------------------------------
local apps: { [string]: App } = {
    ["Warp"] = { bundleId = "dev.warp.Warp-Stable", workspace = 1, span = 1 / 3 },

    ["VS Code"] = { bundleId = "com.microsoft.VSCode", workspace = 3 },
    ["CLion"] = { bundleId = "com.jetbrains.CLion", workspace = 3 },
    ["DataGrip"] = { bundleId = "com.jetbrains.datagrip", workspace = 3 },
    ["GoLand"] = { bundleId = "com.jetbrains.goland", workspace = 3 },
    ["IntelliJ IDEA"] = { bundleId = "com.jetbrains.intellij", workspace = 3 },
    ["PyCharm"] = { bundleId = "com.jetbrains.pycharm", workspace = 3 },
    ["Rider"] = { bundleId = "com.jetbrains.rider", workspace = 3 },
    ["RustRover"] = { bundleId = "com.jetbrains.rustrover", workspace = 3 },
    ["WebStorm"] = { bundleId = "com.jetbrains.WebStorm", workspace = 3 },

    ["Proton Mail"] = { bundleId = "ch.protonmail.desktop", workspace = 4 },
    ["Slack"] = { bundleId = "com.tinyspeck.slackmacgap", workspace = 4 },
    ["Teams"] = { bundleId = "com.microsoft.teams2", workspace = 4 },

    ["Finder"] = { bundleId = "com.apple.finder", workspace = 5 },
    ["Brave"] = { bundleId = "com.brave.Browser", workspace = 6 },
    ["Chrome"] = { bundleId = "com.google.Chrome", workspace = 8 },
}

---------------------------------------------------------------------------------------------------
-- 2. Groups: apps are names from section 1, opened in this order. finish is the last workspace.
---------------------------------------------------------------------------------------------------
local groups: { Group } = {
    {
        name = "Desk",
        chord = "Control+Option+Shift+D",
        finish = 1,
        apps = { "Warp", "VS Code", "Chrome", "Proton Mail" },
    },
}

---------------------------------------------------------------------------------------------------
-- 3. Other settings
---------------------------------------------------------------------------------------------------
local RECORDER_CHORD = "Control+Option+Shift+W"
local RECORDER_COMMAND = 'exec "$HOME/.local/bin/omnirec" mark --source hotkey'
local DEADLINE_SECONDS = 30 -- stop waiting for windows after this long
local LAUNCH_SECONDS = 3 -- open the next app after this long, even if the last launch has not reported back
local SETTLE_SECONDS = 2 -- quiet time after the last window before the final switch; at least 1

---------------------------------------------------------------------------------------------------
-- Window rules
---------------------------------------------------------------------------------------------------
local ownerOf: { [string]: string } = {}
for name, app in apps do
    local other = ownerOf[app.bundleId]
    if other then
        error(`"{name}" and "{other}" have the same bundle ID; keep one row`)
    end
    ownerOf[app.bundleId] = name
    wm.rule({
        bundleId = app.bundleId,
        assignToWorkspace = tostring(app.workspace),
        initialContainerPrimarySpan = app.span,
    })
end

---------------------------------------------------------------------------------------------------
-- Group opening
---------------------------------------------------------------------------------------------------
type Run = {
    group: Group,
    launched: { [string]: boolean }, -- app names this run opens
    waiting: { [string]: boolean }, -- of those, the ones without a window yet
    confirmed: { [string]: boolean }, -- launches that macOS reported as done
    failed: { string },
    expected: { [string]: boolean }, -- workspaces this run may bring forward by itself
    visited: { [string]: boolean }, -- workspaces that did come forward
    started: boolean, -- at least one app launched, failed or opened a window
    queued: boolean, -- every launch has been requested
    expires: number,
    deadline: ConfigTimer?,
    settle: ConfigTimer?,
}
local active: Run? = nil

local function openApps(ctx: ConfigLookups): { [string]: boolean }?
    local windows = ctx.windows
    if not windows or (ctx.truncated and ctx.truncated.windows) then
        return nil
    end
    local open: { [string]: boolean } = {}
    for _, window in windows do
        local name = window.bundleId and ownerOf[window.bundleId]
        if name then
            open[name] = true
        end
    end
    return open
end

local function switchTo(workspace: number, current: string?)
    if current ~= tostring(workspace) then
        wm.dispatch(wm.cmd.switchWorkspace(workspace))
    end
end

local function finish(run: Run, ctx: ConfigContext)
    if active ~= run then
        return
    end
    active = nil
    if run.deadline then
        run.deadline.cancel()
    end
    if run.settle then
        run.settle.cancel()
    end

    local open = openApps(ctx) or {}
    local problems: { string } = {}
    for _, name in run.group.apps do
        if run.waiting[name] and not open[name] then
            table.insert(problems, if run.confirmed[name] then `no window yet from {name}` else `{name} did not open`)
        end
    end
    for _, name in run.failed do
        table.insert(problems, `could not open {name}`)
    end
    if #problems > 0 then
        wm.notify(`{run.group.name}: {table.concat(problems, ", ")}`)
    end

    if not run.started then
        return
    end

    -- Any workspace this run cannot explain means the owner went there, so leave them alone.
    if ctx.workspace then
        run.visited[ctx.workspace] = true
    end
    for name in run.visited do
        if not run.expected[name] then
            return
        end
    end
    switchTo(run.group.finish, ctx.workspace)
end

-- Starts or extends the quiet period once every app has a window or has failed.
local function settle(run: Run)
    if next(run.waiting) then
        return
    end
    if run.settle then
        run.settle.rearm(SETTLE_SECONDS)
        return
    end
    run.settle = wm.timer({ afterSeconds = SETTLE_SECONDS }, function(ctx: ConfigContext)
        finish(run, ctx)
    end, { reads = { "windows" } })
end

-- One app at a time through /usr/bin/open. omniwm.openApp would abandon the rest of the group
-- when one app is not installed, and does not report launch failures to the script.
local function launchFrom(run: Run, queue: { string }, index: number)
    local name = queue[index]
    if not name then
        run.queued = true
        return
    end

    -- OmniWM never calls back for a launch it refuses, such as while Overview is open. The timer
    -- comes first because a refusal stops the rest of this callback, but not a timer it created.
    local advanced = false
    local function advance()
        if not advanced and active == run then
            advanced = true
            launchFrom(run, queue, index + 1)
        end
    end
    local watchdog = wm.timer({ afterSeconds = LAUNCH_SECONDS }, advance)
    wm.launch({ "/usr/bin/open", "-b", apps[name].bundleId }, function(result: ConfigLaunchResult)
        if active ~= run then
            return
        end
        watchdog.cancel()
        run.started = true
        if result.status == "exited" and result.code == 0 then
            run.confirmed[name] = true
        elseif run.waiting[name] then
            run.waiting[name] = nil
            table.insert(run.failed, name)
            settle(run)
        end
        advance()
    end)
end

local function openGroup(group: Group): ConfigFunction
    return function(ctx: ConfigContext)
        local previous = active
        if previous and os.time() <= previous.expires then
            if previous.started or not previous.queued then
                wm.notify(`{previous.group.name} is still opening`)
                return
            end
            -- Every launch was refused or is stuck, so this press starts again.
            active = nil
            if previous.deadline then
                previous.deadline.cancel()
            end
        end
        local open = openApps(ctx)
        if not open then
            wm.notify(`{group.name}: window list incomplete; nothing opened`)
            return
        end

        local queue: { string } = {}
        for _, name in group.apps do
            if not open[name] and not table.find(queue, name) then
                table.insert(queue, name)
            end
        end
        if #queue == 0 then
            switchTo(group.finish, ctx.workspace)
            return
        end

        local run: Run = {
            group = group,
            launched = {},
            waiting = {},
            confirmed = {},
            failed = {},
            expected = { [tostring(group.finish)] = true },
            visited = {},
            started = false,
            queued = false,
            expires = os.time() + DEADLINE_SECONDS + 5,
            deadline = nil,
            settle = nil,
        }
        if ctx.workspace then
            run.expected[ctx.workspace] = true
        end
        for _, name in queue do
            run.launched[name] = true
            run.waiting[name] = true
            run.expected[tostring(apps[name].workspace)] = true
        end
        run.deadline = wm.timer({ afterSeconds = DEADLINE_SECONDS }, function(late: ConfigContext)
            finish(run, late)
        end, { reads = { "windows" } })
        active = run
        launchFrom(run, queue, 1)
    end
end

wm.on("window.open", function(e: ConfigWindowEdge)
    local run = active
    local name = e.bundleId and ownerOf[e.bundleId]
    if not run or not name or not run.launched[name] then
        return
    end
    run.started = true
    if e.workspaceName then
        run.expected[e.workspaceName] = true
    end
    run.waiting[name] = nil
    settle(run)
end)

wm.on("workspace.active", function(e: ConfigWorkspaceEvent)
    local run = active
    if not run or not e.name then
        return
    end
    run.visited[e.name] = true
    if run.settle then
        settle(run)
    end
end)

for _, group in groups do
    for _, name in group.apps do
        if not apps[name] then
            error(`group "{group.name}" names "{name}", which is not in the applications table`)
        end
    end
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
-- Layout recorder: the shell expands $HOME, and exits 127 when omnirec is absent
---------------------------------------------------------------------------------------------------
wm.keymap.set(RECORDER_CHORD, function()
    wm.launch({ "/bin/sh", "-c", RECORDER_COMMAND }, function(result: ConfigLaunchResult)
        if result.status == "exited" and result.code == 0 then
            wm.notify("Layout problem recorded")
        elseif result.status == "exited" and result.code == 127 then
            wm.notify("Recorder unavailable: omnirec is not installed")
        else
            wm.notify(`Recorder failed: {result.status} {result.code or ""}`)
        end
    end)
end, { label = "Record Layout Problem" })
