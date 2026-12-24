-- Behavior tests for ../init.luau with a stub of the omniwm global. Run with ./run.sh
-- The stub models queueing, timers, capturing launches and events. It is not OmniWM.

local WARP, CODE = "dev.warp.Warp-Stable", "com.microsoft.VSCode"
local CHROME, MAIL = "com.google.Chrome", "ch.protonmail.desktop"

local function start(source: string?)
    local w = {
        now = 1000,
        rules = {},
        chords = {},
        commands = {},
        listeners = {},
        timers = {},
        launches = {},
        opened = {},
        notices = {},
        switches = {},
        focused = {},
        windows = {},
        truncated = nil,
        workspace = "2",
        inCallback = false,
    }

    local function context(reads)
        local wantsWindows = reads and table.find(reads, "windows")
        return {
            workspace = w.workspace,
            windows = if wantsWindows then table.clone(w.windows) else nil,
            truncated = if wantsWindows and w.truncated then { windows = true } else nil,
        }
    end
    local function call(fn, argument, extra)
        w.inCallback = true
        fn(argument, extra)
        w.inCallback = false
    end
    local function effect()
        assert(w.inCallback, "effects are only allowed inside a callback")
    end

    local wm = {}
    wm.cmd = {
        switchWorkspace = function(number)
            return { switch = number }
        end,
    }
    function wm.rule(rule)
        assert(not w.inCallback, "rules are declared at load")
        table.insert(w.rules, rule)
    end
    function wm.command(name, fn, options)
        w.commands[name] = function()
            call(fn, context(options and options.reads))
        end
    end
    wm.keymap = {
        set = function(chord, fn, options)
            assert(not w.chords[chord], "duplicate chord")
            w.chords[chord] = function()
                call(fn, context(options and options.reads))
            end
        end,
    }
    function wm.on(name, fn, options)
        w.listeners[name] = w.listeners[name] or {}
        table.insert(w.listeners[name], { fn = fn, reads = options and options.reads or {} })
    end
    function wm.timer(interval, fn, options)
        assert(interval.afterSeconds >= 1, "timers wait at least one second")
        local timer = { due = w.now + interval.afterSeconds, live = true }
        timer.fire = function()
            timer.live = false
            call(fn, context(options and options.reads))
        end
        table.insert(w.timers, timer)
        return {
            cancel = function()
                timer.live = false
            end,
            rearm = function(seconds)
                assert(seconds >= 1)
                if timer.live then
                    timer.due = w.now + seconds
                end
                return timer.live
            end,
        }
    end
    function wm.launch(argv, callback)
        effect()
        table.insert(w.launches, { argv = argv, callback = callback })
        assert(#w.launches <= 4, "at most four capturing launches")
        if argv[1] == "/usr/bin/open" then
            table.insert(w.opened, argv[3])
        end
    end
    function wm.notify(text)
        effect()
        assert(#text <= 512)
        table.insert(w.notices, text)
    end
    function wm.dispatch(action, ...)
        effect()
        if type(action) == "table" then
            table.insert(w.switches, action.switch)
            w.workspace = tostring(action.switch)
        else
            table.insert(w.focused, { action, ... })
        end
    end

    -- Drivers
    function w.emit(name, event)
        for _, listener in w.listeners[name] or {} do
            call(listener.fn, event)
        end
    end
    function w.visit(workspace)
        w.workspace = workspace
        w.emit("workspace.active", { id = "id-" .. workspace, name = workspace })
    end
    function w.window(bundleId, workspace)
        table.insert(w.windows, { bundleId = bundleId, workspace = workspace })
        w.emit("window.open", { bundleId = bundleId, workspaceName = workspace })
    end
    function w.finishLaunch(result)
        local launch = table.remove(w.launches, 1)
        assert(launch, "no launch is waiting")
        call(launch.callback, result or { status = "exited", code = 0 }, context())
    end
    function w.advance(seconds)
        for _ = 1, seconds do
            w.now += 1
            for _, timer in table.clone(w.timers) do
                if timer.live and timer.due <= w.now then
                    timer.fire()
                end
            end
        end
    end
    function w.liveTimers()
        local count = 0
        for _, timer in w.timers do
            count += if timer.live then 1 else 0
        end
        return count
    end
    w.desk = function()
        w.chords["Control+Option+Shift+D"]()
    end

    local env = setmetatable({
        omniwm = wm,
        os = {
            time = function()
                return w.now
            end,
        },
    }, { __index = getfenv() })
    local ok, message = loadChunk(source or initSource, env)
    return w, ok, message
end

local function equal(actual, expected, what)
    if actual ~= expected then
        error(`{what or "value"}: expected {expected}, got {actual}`, 2)
    end
end
local function list(actual, expected, what)
    equal(table.concat(actual, "|"), table.concat(expected, "|"), what)
end
local function replace(from, to)
    local first, last = string.find(initSource, from, 1, true)
    assert(first and last, "the test expects this text in init.luau: " .. from)
    return string.sub(initSource, 1, first - 1) .. to .. string.sub(initSource, last + 1)
end

local tests = {}

tests["one first-window rule per app"] = function()
    local w, ok, message = start()
    assert(ok, message)
    local seen = {}
    for _, rule in w.rules do
        assert(not seen[rule.bundleId], "duplicate rule")
        seen[rule.bundleId] = rule
        assert(not rule.assignToWorkspaceForAllWindows)
        assert(tonumber(rule.assignToWorkspace), "workspace must be text")
    end
    equal(#w.rules, 16)
    equal(seen[WARP].assignToWorkspace, "1")
    assert(math.abs(seen[WARP].initialContainerPrimarySpan - 1 / 3) < 0.001)
    equal(seen[CODE].initialContainerPrimarySpan, nil)
    equal(seen["com.jetbrains.WebStorm"].assignToWorkspace, "3")
    equal(seen["com.apple.finder"].assignToWorkspace, "5")
    equal(seen["com.brave.Browser"].assignToWorkspace, "6")
    equal(seen[CHROME].assignToWorkspace, "8")
end

tests["editing mistakes fail the load with a clear message"] = function()
    local _, ok, message = start(replace('"com.brave.Browser"', '"com.google.Chrome"'))
    assert(not ok and string.find(message, "same bundle ID"), message)
    _, ok, message = start(replace('"Warp", "VS Code", "Chrome"', '"Wrap", "VS Code", "Chrome"'))
    assert(not ok and string.find(message, "Wrap"), message)
end

tests["opens the group in order, settles, then switches once"] = function()
    local w = start()
    w.desk()
    for _, app in { { WARP, "1" }, { CODE, "3" }, { CHROME, "8" }, { MAIL, "4" } } do
        equal(#w.launches, 1, "one launch at a time")
        w.finishLaunch()
        w.window(app[1], app[2])
        w.visit(app[2])
    end
    list(w.opened, { WARP, CODE, CHROME, MAIL })
    equal(#w.switches, 0, "switch waits for the quiet period")
    w.advance(1)
    w.visit("8") -- a late activation extends the quiet period
    w.advance(1)
    equal(#w.switches, 0)
    w.advance(1)
    list(w.switches, { 1 })
    equal(#w.notices, 0)
    equal(w.liveTimers(), 0, "no timer is left")
    w.advance(60)
    list(w.switches, { 1 })
end

tests["a second press while pending opens nothing"] = function()
    local w = start()
    w.desk()
    w.desk()
    w.commands["Open Group: Desk"]()
    list(w.opened, { WARP })
    equal(#w.notices, 2)
end

tests["a populated group only switches"] = function()
    local w = start()
    for _, id in { WARP, CODE, CHROME, MAIL } do
        table.insert(w.windows, { bundleId = id, workspace = "2", fullscreen = "native" })
    end
    w.desk()
    equal(#w.opened, 0)
    list(w.switches, { 1 })
    w.desk()
    list(w.switches, { 1 }, "already there, so no switch that could bounce back")
end

tests["a truncated window list opens nothing"] = function()
    local w = start()
    w.truncated = true
    w.desk()
    equal(#w.opened, 0)
    equal(#w.switches, 0)
    equal(#w.notices, 1)
end

tests["an app that cannot open does not stop the rest"] = function()
    local w = start()
    w.desk()
    w.finishLaunch({ status = "exited", code = 1 })
    for _, app in { { CODE, "3" }, { CHROME, "8" }, { MAIL, "4" } } do
        w.finishLaunch()
        w.window(app[1], app[2])
    end
    w.advance(2)
    list(w.notices, { "Desk: could not open Warp" })
    list(w.switches, { 1 })
end

tests["every app failing still ends the run"] = function()
    local w = start()
    w.desk()
    for _ = 1, 4 do
        w.finishLaunch({ status = "launch-failed" })
    end
    w.advance(2)
    equal(#w.notices, 1)
    equal(w.liveTimers(), 0)
end

tests["the deadline ends the wait and names missing apps"] = function()
    local w = start()
    w.desk()
    for _ = 1, 4 do
        w.finishLaunch()
    end
    w.window(WARP, "1")
    w.window(CODE, "3")
    w.window(CHROME, "8")
    w.advance(30)
    list(w.notices, { "Desk: no window yet from Proton Mail" })
    list(w.switches, { 1 })
    w.window(MAIL, "4") -- too late to matter
    w.advance(10)
    list(w.switches, { 1 })
end

tests["a deliberate workspace switch is respected"] = function()
    local w = start()
    w.desk()
    w.visit("7")
    for _, app in { { WARP, "1" }, { CODE, "3" }, { CHROME, "8" }, { MAIL, "4" } } do
        w.finishLaunch()
        w.window(app[1], app[2])
        w.visit(app[2])
    end
    w.advance(40)
    equal(#w.switches, 0)
    w.desk() -- the run is over, so the group works again
    list(w.switches, { 1 })
end

tests["a window restored to another workspace is not a deliberate switch"] = function()
    local w = start()
    w.desk()
    for _, app in { { WARP, "1" }, { CODE, "7" }, { CHROME, "8" }, { MAIL, "4" } } do
        w.finishLaunch()
        w.visit(app[2]) -- the activation can be delivered before window.open
        w.window(app[1], app[2])
    end
    w.advance(2)
    list(w.switches, { 1 })
end

tests["refused launches end with a notice, no switch and no lasting block"] = function()
    local w = start()
    w.desk()
    for _ = 1, 4 do
        table.clear(w.launches) -- OmniWM never calls back for a refused launch
        w.advance(3)
    end
    w.advance(18)
    list(w.opened, { WARP, CODE, CHROME, MAIL })
    list(w.notices, { "Desk: Warp did not open, VS Code did not open, Chrome did not open, Proton Mail did not open" })
    equal(#w.switches, 0)
    equal(w.liveTimers(), 0)
    w.desk()
    equal(#w.opened, 5)
end

tests["a press after every launch was refused starts again at once"] = function()
    local w = start()
    w.desk()
    for _ = 1, 4 do
        table.clear(w.launches)
        w.advance(3)
    end
    w.desk()
    equal(#w.opened, 5)
    equal(#w.notices, 0)
    w.advance(18) -- the first run's deadline must not end the second run
    for _, app in { { WARP, "1" }, { CODE, "3" }, { CHROME, "8" }, { MAIL, "4" } } do
        w.window(app[1], app[2])
    end
    w.advance(2)
    list(w.switches, { 1 })
end

tests["a stuck launch does not hold up the other apps"] = function()
    local w = start()
    w.desk()
    local stuck = table.remove(w.launches, 1)
    w.advance(3)
    for _, app in { { CODE, "3" }, { CHROME, "8" }, { MAIL, "4" } } do
        w.finishLaunch()
        w.window(app[1], app[2])
    end
    list(w.opened, { WARP, CODE, CHROME, MAIL })
    w.advance(27)
    list(w.notices, { "Desk: Warp did not open" })
    list(w.switches, { 1 })
    table.insert(w.launches, stuck)
    w.finishLaunch({ status = "timed-out" }) -- arrives after the run ended
    equal(#w.notices, 1)
    equal(#w.opened, 4)
end

tests["a slow launch that reports late opens nothing twice"] = function()
    local w = start()
    w.desk()
    local slow = table.remove(w.launches, 1)
    w.advance(3)
    table.insert(w.launches, 1, slow)
    w.finishLaunch()
    w.window(WARP, "1")
    for _, app in { { CODE, "3" }, { CHROME, "8" }, { MAIL, "4" } } do
        w.finishLaunch()
        w.window(app[1], app[2])
    end
    w.advance(2)
    list(w.opened, { WARP, CODE, CHROME, MAIL })
    list(w.switches, { 1 })
    equal(#w.notices, 0)
    equal(w.liveTimers(), 0)
end

tests["fullscreen recipe focuses only a native fullscreen target"] = function()
    local w = start()
    w.emit("workspace.active", { id = "A", name = "6", focusTarget = { id = "W", nativeFullscreen = false } })
    equal(#w.focused, 0)
    w.emit("workspace.active", { id = "A", name = "6", focusTarget = { id = "W", nativeFullscreen = true } })
    equal(#w.focused, 1)
    equal(w.focused[1][3], "W")
    equal(w.focused[1][4].targetOf, "A")
end

tests["recorder reports each outcome"] = function()
    local w = start()
    local press = w.chords["Control+Option+Shift+W"]
    for _, result in { { status = "exited", code = 0 }, { status = "exited", code = 127 }, { status = "timed-out" } } do
        press()
        list(w.launches[1].argv, { "/bin/sh", "-c", 'exec "$HOME/.local/bin/omnirec" mark --source hotkey' })
        w.finishLaunch(result)
    end
    equal(#w.notices, 3)
    equal(w.notices[1], "Layout problem recorded")
    assert(string.find(w.notices[2], "not installed"))
    assert(string.find(w.notices[3], "timed%-out"))
end

local failures = 0
local count = 0
for name, test in tests do
    count += 1
    local ok, message = pcall(test)
    print(`{if ok then "ok    " else "FAILED"} {name}{if ok then "" else "\n       " .. tostring(message)}`)
    failures += if ok then 0 else 1
end
print(`{count - failures} of {count} tests passed`)
if failures > 0 then
    error("tests failed", 0)
end
