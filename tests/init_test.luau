-- Behavior tests for ../init.luau with a stub of the omniwm global. Run with ./run.sh
-- The stub models queueing, timers, capturing launches and events. It is not OmniSpaceWM.

-- The groups in init.luau belong to the owner, so the tests replace them with their own.

local A, B, C, D = "test.a", "test.b", "test.c", "test.d"
local HOME = "2" -- the workspace in use when a test starts

local function equal(actual, expected, what)
    if actual ~= expected then
        error(`{what or "value"}: expected {expected}, got {actual}`, 2)
    end
end
local function list(actual, expected, what)
    equal(table.concat(actual, "|"), table.concat(expected, "|"), what)
end
local function withGroups(groups: string): string
    local opening = "\nlocal groups: { Group } = {\n"
    local first, last = string.find(initSource, opening, 1, true)
    assert(first and last, "init.luau has no groups table")
    local closing = string.find(initSource, "\n}\n", last, true)
    assert(closing, "the groups table has no end")
    return string.sub(initSource, 1, last) .. groups .. string.sub(initSource, closing)
end

local TEST_GROUPS = [[
    {
        name = "Test",
        chord = "Control+Option+Shift+T",
        apps = {
            { name = "App A", bundleId = "test.a" },
            { name = "App B", bundleId = "test.b" },
            { name = "App C", bundleId = "test.c" },
            { name = "App D", bundleId = "test.d" },
            { name = "App A again", bundleId = "test.a" },
        },
    },
    { name = "Other", apps = { { name = "App E", bundleId = "test.e" } } },]]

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
        focused = {},
        moved = {},
        refusals = 0, -- how many of the next moves OmniSpaceWM refuses
        windows = {},
        truncated = nil,
        workspace = HOME,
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
    local function move(id, workspace)
        table.insert(w.moved, `{id}>{workspace}`)
        for _, window in w.windows do
            if window.id == id then
                window.workspace = workspace
                return
            end
        end
        error("moved an unknown window")
    end
    -- Window moves run after the callback, and the first refused one drops the rest.
    local function call(fn, argument, extra)
        w.inCallback = true
        w.queue = {}
        fn(argument, extra)
        w.inCallback = false
        for _, action in w.queue do
            if w.refusals > 0 then
                w.refusals -= 1
                break
            end
            move(action[1], action[2])
        end
    end
    local function effect()
        assert(w.inCallback, "effects are only allowed inside a callback")
    end

    local wm = {}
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
            timer.due = math.huge
            call(fn, context(options and options.reads))
            timer.live = timer.live and timer.due < math.huge -- a one-shot timer may rearm itself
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
            list(argv, { "/usr/bin/open", "-g", "-b", argv[4] })
            table.insert(w.opened, argv[4])
        end
    end
    function wm.notify(text)
        effect()
        assert(#text <= 512)
        table.insert(w.notices, text)
    end
    function wm.dispatch(kind, action, id, argument)
        effect()
        assert(kind == "window", "the script never switches workspaces")
        if action == "move-to-workspace" then
            assert(type(argument) == "string", "a string names the workspace")
            table.insert(w.queue, { id, argument })
        else
            assert(action == "focus")
            table.insert(w.focused, { id, argument })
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
    -- A new window opens on the workspace in use, unless the test names another.
    function w.window(bundleId, workspace, floating)
        local id = `{bundleId}#{#w.windows + 1}`
        local row = { id = id, bundleId = bundleId, workspace = workspace or w.workspace, floating = floating == true }
        table.insert(w.windows, row)
        w.emit("window.open", { id = id, bundleId = bundleId, workspaceName = row.workspace })
        return row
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
    w.press = function()
        w.chords["Control+Option+Shift+T"]()
    end

    local env = setmetatable({
        omniwm = wm,
        os = {
            time = function()
                return w.now
            end,
        },
    }, { __index = getfenv() })
    local ok, message = loadChunk(source or withGroups(TEST_GROUPS), env)
    return w, ok, message
end

local tests = {}

tests["the file loads as shipped, and declares no window rules"] = function()
    local w, ok, message = start(initSource)
    assert(ok, message)
    equal(#w.rules, 0)
    assert(w.chords["Control+Option+Shift+W"], "the recorder hotkey is bound")
end

tests["with no groups, only the recorder and the event handlers exist"] = function()
    local w, ok, message = start(withGroups(""))
    assert(ok, message)
    equal(next(w.commands), nil)
    local chords = {}
    for chord in w.chords do
        table.insert(chords, chord)
    end
    list(chords, { "Control+Option+Shift+W" })
    w.window(A)
    w.visit("5")
    equal(w.liveTimers(), 0)
    equal(#w.moved + #w.notices, 0)
end

tests["the example in the comments is a working group"] = function()
    local lines = {}
    local inside = false
    for line in string.gmatch(initSource, "[^\n]+") do
        inside = inside or line == "--        {"
        if inside then
            table.insert(lines, (string.gsub(line, "^%-%-    ", "")))
            if line == "--        }," then
                break
            end
        end
    end
    local w, ok, message = start(withGroups(table.concat(lines, "\n")))
    assert(ok, message)
    w.commands["Open Group: Example"]()
    list(w.opened, { "com.apple.TextEdit" })
end

tests["opens the apps in order, each once, where the owner is"] = function()
    local w = start()
    w.press()
    for _, id in { A, B, C, D } do
        equal(#w.launches, 1, "one launch at a time")
        w.finishLaunch()
        w.window(id)
    end
    list(w.opened, { A, B, C, D })
    w.advance(2)
    equal(w.liveTimers(), 0, "no timer is left")
    w.advance(60)
    equal(#w.moved + #w.notices, 0)
end

tests["a second press while pending opens nothing"] = function()
    local w = start()
    w.press()
    w.press()
    w.commands["Open Group: Test"]()
    w.commands["Open Group: Other"]()
    list(w.opened, { A })
    equal(#w.notices, 3)
end

tests["a group that is already open opens nothing"] = function()
    local w = start()
    for _, id in { A, B, C, D } do
        table.insert(w.windows, { id = id, bundleId = id, workspace = "7", fullscreen = "native" })
    end
    w.press()
    equal(#w.opened + #w.moved + w.liveTimers(), 0)
    list(w.notices, { "Test is already open" })
end

tests["only the missing apps open, and open ones stay where they are"] = function()
    local w = start()
    table.insert(w.windows, { id = "x", bundleId = A, workspace = "7" })
    table.insert(w.windows, { id = "y", bundleId = C, workspace = "8" })
    w.press()
    for _, id in { B, D } do
        w.finishLaunch()
        w.window(id)
    end
    w.advance(2)
    list(w.opened, { B, D })
    equal(#w.moved + #w.notices + w.liveTimers(), 0)
end

tests["a truncated window list opens nothing"] = function()
    local w = start()
    w.truncated = true
    w.press()
    equal(#w.opened, 0)
    equal(#w.notices, 1)
end

tests["an app that cannot open does not stop the rest"] = function()
    local w = start()
    w.press()
    w.finishLaunch({ status = "exited", code = 1 })
    for _, id in { B, C, D } do
        w.finishLaunch()
        w.window(id)
    end
    w.advance(2)
    list(w.notices, { "Test: could not open App A" })
    equal(w.liveTimers(), 0)
end

tests["every app failing still ends the run"] = function()
    local w = start()
    w.press()
    for _ = 1, 4 do
        w.finishLaunch({ status = "launch-failed" })
    end
    w.advance(2)
    equal(#w.notices, 1)
    equal(w.liveTimers(), 0)
end

tests["the deadline ends the wait and names missing apps"] = function()
    local w = start()
    w.press()
    for _ = 1, 4 do
        w.finishLaunch()
    end
    for _, id in { A, B, C } do
        w.window(id)
    end
    w.advance(30)
    list(w.notices, { "Test: no window yet from App D" })
    equal(w.liveTimers(), 0)
    w.visit("5")
    w.window(D) -- too late: the owner has been told, so it stays where it opens
    w.advance(10)
    equal(#w.moved, 0)
end

tests["windows that open after the owner moves on go back to the group"] = function()
    local w = start()
    w.press()
    w.finishLaunch()
    w.window(A)
    w.visit("5")
    for _, id in { B, C, D } do
        w.finishLaunch()
        w.window(id)
    end
    w.advance(1)
    equal(#w.moved, 0, "a move waits until the app has finished taking focus")
    w.advance(1)
    list(w.moved, { "test.b#2>2", "test.c#3>2", "test.d#4>2" })
    equal(w.workspace, "5", "the owner stays")
    w.advance(2)
    equal(w.liveTimers(), 0)
    equal(#w.moved, 3, "each window moves once")
    equal(#w.notices + #w.focused, 0)
end

tests["a stray moves while a slow app is still pending"] = function()
    local w = start()
    w.press()
    w.visit("5")
    for _ = 1, 4 do
        w.finishLaunch()
    end
    w.window(A)
    w.advance(4)
    list(w.moved, { "test.a#1>2" })
    w.window(A) -- opened by the owner, not by the launch
    w.advance(4)
    equal(#w.moved, 1)
    for _, id in { B, C, D } do
        w.window(id)
    end
    w.advance(4)
    equal(#w.moved, 4)
    equal(w.liveTimers(), 0)
end

tests["several windows of one launch all go to the group"] = function()
    local w = start()
    w.press()
    w.visit("5")
    for _ = 1, 4 do
        w.finishLaunch()
    end
    w.window(A)
    w.advance(1)
    w.window(A)
    w.advance(2)
    list(w.moved, { "test.a#1>2", "test.a#2>2" })
end

tests["a window OmniSpaceWM restored elsewhere joins the group"] = function()
    local w = start()
    w.press()
    w.finishLaunch()
    w.window(A, "7")
    w.advance(2)
    list(w.moved, { "test.a#1>2" })
end

tests["windows the owner moved, closed or made fullscreen are left alone"] = function()
    local w = start()
    w.press()
    w.visit("5")
    for _ = 1, 4 do
        w.finishLaunch()
    end
    w.window(A).workspace = "6"
    w.window(B).fullscreen = "native"
    w.window(C)
    table.remove(w.windows)
    w.window(D)
    w.advance(2)
    list(w.moved, { "test.d#3>2" })
    w.advance(28) -- C might have closed a splash screen, so the wait goes on until the deadline
    equal(#w.moved, 1)
    equal(#w.notices + w.liveTimers(), 0)
end

tests["a refused move is tried again without blocking the others"] = function()
    local w = start()
    w.press()
    w.visit("5")
    for _, id in { A, B, C, D } do
        w.finishLaunch()
        w.window(id)
    end
    w.refusals = 1
    w.advance(2)
    equal(#w.moved, 0)
    w.advance(2)
    list(w.moved, { "test.b#2>2", "test.c#3>2", "test.d#4>2", "test.a#1>2" })
    w.advance(2)
    equal(w.liveTimers(), 0)
end

tests["moves that are always refused end at the deadline"] = function()
    local w = start()
    w.press()
    w.visit("5")
    for _, id in { A, B, C, D } do
        w.finishLaunch()
        w.window(id)
    end
    w.refusals = math.huge
    w.advance(30)
    equal(w.liveTimers(), 0)
    equal(#w.moved, 0)
end

tests["refused launches end with a notice and no lasting block"] = function()
    local w = start()
    w.press()
    for _ = 1, 4 do
        table.clear(w.launches) -- OmniSpaceWM never calls back for a refused launch
        w.advance(3)
    end
    w.advance(27) -- the last launch was at 9 seconds
    list(w.opened, { A, B, C, D })
    list(w.notices, { "Test: App A did not open, App B did not open, App C did not open, App D did not open" })
    equal(w.liveTimers(), 0)
    w.press()
    equal(#w.opened, 5)
end

tests["a press while a silent launch may be under way opens nothing"] = function()
    local w = start()
    w.commands["Open Group: Other"]()
    w.advance(4)
    w.commands["Open Group: Other"]()
    list(w.opened, { "test.e" })
    list(w.notices, { "Other is still opening" })
    w.finishLaunch()
    w.advance(20)
    w.commands["Open Group: Other"]()
    list(w.opened, { "test.e" }, "launched, but no window yet")
    w.window("test.e")
    w.advance(2)
    equal(w.liveTimers(), 0)
end

tests["the wait lasts until the last launch must have reported"] = function()
    local w = start()
    w.press()
    w.advance(38) -- D was launched at 9 seconds and may report until 39
    w.press()
    list(w.opened, { A, B, C, D })
    list(w.notices, { "Test is still opening" })
    w.advance(1)
    equal(#w.notices, 2)
    equal(w.liveTimers(), 0)
    table.clear(w.launches)
    w.press()
    list(w.opened, { A, B, C, D, A })
end

tests["a splash screen does not end the wait for the main window"] = function()
    local w = start()
    w.commands["Open Group: Other"]()
    w.finishLaunch()
    w.window("test.e", nil, true)
    w.advance(3)
    w.visit("5")
    w.window("test.e")
    w.advance(2)
    list(w.moved, { "test.e#2>2" })
    w.advance(2)
    equal(#w.notices + w.liveTimers(), 0)
end

tests["a splash screen that closes first does not end the wait either"] = function()
    local w = start()
    w.commands["Open Group: Other"]()
    w.finishLaunch()
    w.window("test.e", nil, true)
    table.remove(w.windows)
    w.advance(3)
    w.commands["Open Group: Other"]()
    list(w.opened, { "test.e" })
    w.visit("5")
    w.window("test.e")
    w.advance(2)
    list(w.moved, { "test.e#1>2" })
    w.advance(2)
    equal(w.liveTimers(), 0)
end

tests["an app with only floating windows is not reported or opened again"] = function()
    local w = start()
    w.commands["Open Group: Other"]()
    w.window("test.e", nil, true)
    w.finishLaunch({ status = "timed-out" }) -- its window shows that it opened
    w.advance(3)
    w.commands["Open Group: Other"]()
    list(w.notices, { "Other is already open" })
    w.advance(27)
    equal(#w.notices, 1)
    equal(#w.opened, 1)
    equal(w.liveTimers(), 0)
end

tests["an app with only floating windows does not hold up another group"] = function()
    local w = start()
    w.commands["Open Group: Other"]()
    w.finishLaunch()
    w.window("test.e", nil, true)
    w.advance(3)
    w.press()
    list(w.opened, { "test.e", A })
    equal(#w.notices, 0)
    w.advance(27) -- the first group's deadline must not end the second
    equal(#w.notices, 0)
end

tests["a stuck launch does not hold up the other apps"] = function()
    local w = start()
    w.press()
    local stuck = table.remove(w.launches, 1)
    w.advance(3)
    for _, id in { B, C, D } do
        w.finishLaunch()
        w.window(id)
    end
    list(w.opened, { A, B, C, D })
    w.advance(30)
    list(w.notices, { "Test: App A did not open" })
    table.insert(w.launches, stuck)
    w.finishLaunch({ status = "timed-out" }) -- arrives after the run ended
    equal(#w.notices, 1)
    equal(#w.opened, 4)
end

tests["a slow launch that reports late opens nothing twice"] = function()
    local w = start()
    w.press()
    local slow = table.remove(w.launches, 1)
    w.advance(3)
    table.insert(w.launches, 1, slow)
    w.finishLaunch()
    w.window(A)
    for _, id in { B, C, D } do
        w.finishLaunch()
        w.window(id)
    end
    w.advance(2)
    list(w.opened, { A, B, C, D })
    equal(#w.notices + w.liveTimers(), 0)
end

tests["fullscreen recipe focuses only a native fullscreen target"] = function()
    local w = start()
    w.emit("workspace.active", { id = "A", name = "6", focusTarget = { id = "W", nativeFullscreen = false } })
    equal(#w.focused, 0)
    w.emit("workspace.active", { id = "A", name = "6", focusTarget = { id = "W", nativeFullscreen = true } })
    equal(#w.focused, 1)
    equal(w.focused[1][1], "W")
    equal(w.focused[1][2].targetOf, "A")
end

tests["recorder reports each outcome"] = function()
    local w = start()
    local press = w.chords["Control+Option+Shift+W"]
    for _, result in { { status = "exited", code = 0 }, { status = "exited", code = 127 }, { status = "timed-out" } } do
        press()
        list(w.launches[1].argv, { "/bin/sh", "-c", 'exec "$HOME/.local/bin/osrec" mark --source hotkey' })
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
