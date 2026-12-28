-- a11y-cleanup: the collector's work spread over the frames.
local root = assert(arg[1])
local checks = 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local M = assert(loadfile(root .. "/lua/a11y-cleanup.lua"))()

-- A collector that needs a number of steps of half a millisecond for a round.
local function fake(steps)
    local g = { kb = 40 * 1024, running = true, need = steps, now = 0, taken = 0 }
    function g.gc(what)
        if what == "count" then return g.kb end
        if what == "stop" then g.running = false; return 0 end
        if what == "restart" then g.running = true; return 0 end
        g.now = g.now + 0.5
        g.taken = g.taken + 1
        if g.taken % g.need == 0 then g.kb = 40 * 1024; return true end
        return false
    end
    return g, M.new(g.gc, function() return g.now end)
end
do
    local g, c = fake(100)
    c.start()
    check(not g.running, "Lua's own collector stands still")
    c.frame(16)
    check(g.taken == 0, "nothing is done while the memory has hardly grown")
    g.kb = 72 * 1024
    c.frame(16)
    check(g.taken == 3, "a frame of 16 ms gives 1.3 ms: " .. g.taken .. " steps")
    g.taken = 0; c.frame(50)
    check(g.taken == 8, "a frame of 50 ms gives 4: " .. g.taken)
    g.taken = 0; g.kb = 400 * 1024; c.frame(16)
    check(g.now > 0 and g.taken == 24, "memory running ahead gets more, 12 ms at most: " .. g.taken)
    local frames = 0
    g.kb = 72 * 1024
    while c.rounds == 0 and frames < 100 do frames = frames + 1; c.frame(16) end
    check(c.rounds == 1, "a round comes to its end")
    g.taken = 0; c.frame(16)
    check(g.taken == 0, "and the next waits for the memory to grow again")
    c.stop()
    check(g.running, "stopped, it hands the collector back")
end
-- The real collector: garbage at the pace of a busy walk, and the memory stays within bounds.
do
    collectgarbage(); collectgarbage()
    local c = M.new(collectgarbage, function() return os.clock() * 1000 end)
    c.start()
    local from, peak = collectgarbage("count"), 0
    for frame = 1, 1200 do
        for i = 1, 1500 do local row = { key = "row" .. frame .. "/" .. i, label = "x" } end
        c.frame(16)
        peak = math.max(peak, collectgarbage("count"))
    end
    check(c.rounds >= 2 and peak < from + 200 * 1024, "the memory stays bounded: " .. math.floor(peak / 1024) .. " MB, " .. c.rounds .. " rounds")
    c.stop()
    check(collectgarbage("isrunning"), "and Lua's own collector runs again")
end
-- In the game: the last handler of the tick, ended by a fault or by the layer's stop.
do
    local subs, errors = {}, 0
    Ext = { Utils = { MonotonicTime = function() return 0 end, PrintError = function() errors = errors + 1 end },
        Events = { Tick = { Subscribe = function(_, fn, options) subs[#subs + 1] = { fn = fn, options = options }; return #subs end,
            Unsubscribe = function(_, id) subs[id] = nil end } } }
    check(M.start() and M.start() and #subs == 1 and subs[1].options.Priority < 0, "it runs once, after the frame's other work")
    check(not collectgarbage("isrunning"), "with the collector in hand")
    subs[1].fn({ Time = { DeltaTime = "x" } })
    check(errors == 1 and collectgarbage("isrunning") and not subs[1], "a fault is said and hands the collector back")
    M.start(); M.stop()
    check(collectgarbage("isrunning") and not next(subs), "and so does stopping the layer")
    M.start()
    local last = select(2, next(subs)).fn
    M.stop(); last({ Time = { DeltaTime = 0.016 } })
    check(errors == 1, "stopped within a frame, its last call is no fault")
end
-- The optional bootstrap can ignore a failed start. Other mods still need Lua's collector.
do
    local attempts, active = 0, nil
    Ext.Events.Tick = {
        Subscribe = function(_, fn)
            attempts = attempts + 1
            if attempts == 1 then error("subscription failed") end
            if attempts == 2 then return nil end
            active = fn
            return attempts
        end,
        Unsubscribe = function(_, id) if id == attempts then active = nil end end
    }
    for i = 1, 2 do
        local ok, started = pcall(M.start)
        check((not ok or not started) and attempts == i and collectgarbage("isrunning"),
            "a rejected subscription leaves Lua running and allows retry " .. i)
    end
    check(M.start() and attempts == 3 and active and not collectgarbage("isrunning"), "the retry really subscribed")
    M.stop()
    check(not active and collectgarbage("isrunning"), "stopping after a retry releases the handler and collector")
    local gc = collectgarbage
    collectgarbage = function(op, ...)
        if op == "stop" then gc("stop"); error("startup interrupted") end
        return gc(op, ...)
    end
    local ok = pcall(M.start)
    collectgarbage = gc
    check(not ok and not active and gc("isrunning"), "a failure after subscription restores both resources")
    collectgarbage("stop")
    M.start(); M.stop()
    check(not collectgarbage("isrunning") and not active, "leave a collector stopped by another mod alone")
    collectgarbage("restart")
end
print(checks .. " cleanup checks passed")
