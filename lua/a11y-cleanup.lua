-- The disposal of memory Lua no longer uses, spread over the frames.
--
-- Lua's own collector pays for its work in the moment something is made: after a page read or a scan
-- had made a megabyte, one frame swept and freed 10 to 80 MB, and stood still for 100 to 500 ms
-- (2026-12-26: 43 of the 52 frames our ticks held for 100 ms or more, in 42 minutes). Here the
-- collector is stopped from doing that, and does its work at the end of every frame instead, in its
-- smallest steps, for as long as the frame's share allows.
--
-- Only the disposal is spread. Nothing anyone reads, hears or presses waits for it: a tick's work
-- is done before it, whole and at once, as ever.
--
-- A round begins once the memory has grown by half over what the last round left (32 MB at least)
-- and goes on over the frames until it is through. Its share of a frame is SHARE of the frame's
-- length, so a slow computer, with few long frames, gets through as much in a second as a fast one.
-- When the memory runs ahead of it the share grows with the square of the overrun, up to MOST_MS:
-- a longer frame, never memory without end.
--
-- The collector is the Lua state's, which every mod shares; stopping the layer hands it back.
local M = {}
M.GROWTH, M.GROWTH_KB = 1.5, 32 * 1024
M.SHARE, M.LEAST_MS, M.MOST_MS = 0.08, 1, 12

-- gc: collectgarbage, clock: milliseconds; a test hands in its own.
function M.new(gc, clock, log)
    local c = { rounds = 0 }
    local left, round
    function c.start()
        left = gc("count")
        gc("stop")
    end
    function c.stop() gc("restart"); round = nil end
    function c.trigger() return math.max(left * M.GROWTH, left + M.GROWTH_KB) end
    function c.frame(frameMs)
        local kb, trigger = gc("count"), c.trigger()
        if not round then
            if kb < trigger then return end
            round = { from = kb, frames = 0, ms = 0, longest = 0 }
        end
        local over = math.max(kb / trigger, 1)
        local share = math.min(math.max(frameMs * M.SHARE, M.LEAST_MS) * over * over, M.MOST_MS)
        local started = clock()
        local done
        repeat done = gc("step", 0) until done or clock() - started >= share
        local spent = clock() - started
        round.frames, round.ms, round.longest = round.frames + 1, round.ms + spent, math.max(round.longest, spent)
        if done then
            left = gc("count")
            c.rounds = c.rounds + 1
            if log then
                log("round %d: %.0f to %.0f MB in %d frames, %.0f ms in all, %.1f at most in one", c.rounds,
                    round.from / 1024, left / 1024, round.frames, round.ms, round.longest)
            end
            round = nil
        end
    end
    return c
end

local running, subscription
function M.start()
    if running then return true end
    -- This state is shared. Leave a collector already stopped by someone else alone.
    if not collectgarbage("isrunning") then return false end
    local micro = Ext.Utils.MicrosecTime
    local function clock() return micro and micro() / 1000 or Ext.Utils.MonotonicTime() end
    local channel = _G.Log and _G.Log.channel("cleanup", {})
    local worker = M.new(collectgarbage, clock, channel and channel.line)
    -- Register first. Subscribe can throw or return no ID for a missing event.
    -- Neither failure may stop collection or leave a retry thinking it succeeded.
    local tick = Ext.Events.Tick
    local subscribed, id = pcall(tick.Subscribe, tick, function(event)
        -- Stopped by an earlier handler of this very frame (the layer reloading): the extender
        -- still calls this one once more.
        if running ~= worker then return end
        local ok, err = pcall(function() worker.frame((event.Time and event.Time.DeltaTime or 0.016) * 1000) end)
        if not ok then
            M.stop()
            Ext.Utils.PrintError("[a11y] cleanup: " .. tostring(err) .. " - Lua's own collector takes over")
        end
    end, { Priority = -100000 })
    if not subscribed or not id then return false end
    local ok, err = pcall(worker.start)
    if not ok then
        pcall(tick.Unsubscribe, tick, id)
        worker.stop()
        error(err, 0)
    end
    running, subscription = worker, id
    return true
end
function M.stop()
    if not running then return end
    local worker, id = running, subscription
    running, subscription = nil, nil
    worker.stop()
    pcall(function() Ext.Events.Tick:Unsubscribe(id) end)
end
return M
