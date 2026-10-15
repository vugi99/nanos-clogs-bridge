-- Client/Tests/TestHelpers.lua
---@diagnostic disable: duplicate-set-field
-- Shared helpers for clogs-bridge client-side tests: a captured test double
-- for Events.CallRemote and marker-based lookups. Loaded via
-- Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua") (test files run
-- in the collider sandbox, where the "current package" for require resolution
-- is collider). All helpers are synchronous - no engine-tick waits.

---Runs fn with Events.CallRemote patched to capture every call into a table.
---The original is always restored (pcall pattern), even on assertion failure.
---@param fn fun(captured: table[]) Callback receiving the captured calls
---@return table[] captured List of { ... } vararg captures
local function WithCapturedCallRemote(fn)
    local captured = {}
    local original = Events.CallRemote
    Events.CallRemote = function(...)
        table.insert(captured, { n = select("#", ...), ... })
    end
    local ok, err = pcall(fn, captured)
    Events.CallRemote = original
    if not ok then error(err, 2) end
    return captured
end

---Returns the first captured SubmitLog entry whose Text contains marker.
---@param captured table[] Captured Events.CallRemote calls
---@param marker string Unique text marker
---@return ClogsLogEntry|nil entry
local function FindCaptured(captured, marker)
    for _, call in ipairs(captured) do
        if call[1] == "ClogsBridge:SubmitLog" and type(call[3]) == "table"
            and tostring(call[3].Text):find(marker, 1, true) then
            return call[3]
        end
    end
    return nil
end

---Counts captured SubmitLog calls whose Text contains marker.
---@param captured table[] Captured Events.CallRemote calls
---@param marker string Unique text marker
---@return integer count
local function CountCaptured(captured, marker)
    local count = 0
    for _, call in ipairs(captured) do
        if call[1] == "ClogsBridge:SubmitLog" and type(call[3]) == "table"
            and tostring(call[3].Text):find(marker, 1, true) then
            count = count + 1
        end
    end
    return count
end

---Runs fn with Console.Warn patched to capture instead of reaching the engine.
---Bridge-originated warnings (e.g. duplicate StartCapture) would otherwise fire
---a real LogEntry asynchronously after the test ends, leaking into the live
---session file; capturing keeps the tests hermetic. Restored in all paths.
---@param fn fun(lines: string[]) Callback receiving the captured warnings
---@return string[] lines Captured warning messages
local function WithCapturedWarns(fn)
    local lines = {}
    local original = Console.Warn
    Console.Warn = function(msg) table.insert(lines, tostring(msg)) end
    local ok, err = pcall(fn, lines)
    Console.Warn = original
    if not ok then error(err, 2) end
    return lines
end

---🟧 Client
---@class ClogsOwnedClientFixture
---@field forwarded ClogsLogEntry[]
---@field warnings string[]
---@field subscriptions function[]
---@field timers table[]
---@field cleared_timers integer[]
---@field intervals table[]
---@field cleared_intervals integer[]
---@field settings ClogsSettingsRuntime
---@field buffer ClogsBufferRuntime
---@field capture ClogsCaptureRuntime
---@field Dispose fun()

---🟧 Client
---Creates isolated client settings, buffer, capture and timer state for a test.
---@return ClogsOwnedClientFixture fixture
local function NewOwnedClientFixture()
    local fixture = {
        forwarded = {},
        warnings = {},
        subscriptions = {},
        timers = {},
        cleared_timers = {},
        intervals = {},
        cleared_intervals = {},
    }
    ---@cast fixture ClogsOwnedClientFixture
    local next_timer_id = 0
    local timer_api = {}

    local function RegisterTimer(collection, callback, delay)
        next_timer_id = next_timer_id + 1
        local id = next_timer_id
        table.insert(collection, { id = id, callback = callback, delay = delay })
        return id
    end

    function timer_api.SetInterval(callback, interval_ms)
        return RegisterTimer(fixture.intervals, callback, interval_ms)
    end
    function timer_api.ClearInterval(id)
        table.insert(fixture.cleared_intervals, id)
    end
    function timer_api.SetTimeout(callback, delay_ms)
        return RegisterTimer(fixture.timers, callback, delay_ms)
    end
    function timer_api.ClearTimeout(id)
        table.insert(fixture.cleared_timers, id)
    end

    local buffer_runtime
    fixture.settings = ClogsBridge.NewSettingsRuntime({
        warn = function(message)
            table.insert(fixture.warnings, tostring(message))
        end,
        on_buffer_enabled_changed = function(enabled)
            if buffer_runtime then buffer_runtime.OnBufferEnabledChanged(enabled) end
        end,
        restart_flush_timer = function()
            if buffer_runtime then buffer_runtime.RestartFlushTimer() end
        end,
    })
    buffer_runtime = ClogsBridge.NewBufferRuntime(
        timer_api,
        fixture.settings.GetSetting,
        function(entry)
            table.insert(fixture.forwarded, entry)
        end)
    fixture.buffer = buffer_runtime
    fixture.capture = ClogsBridge.NewCaptureRuntime({
        timer = timer_api,
        warn = function(message)
            table.insert(fixture.warnings, tostring(message))
        end,
        subscribe = function(callback)
            table.insert(fixture.subscriptions, callback)
        end,
        unsubscribe = function(callback)
            for index = #fixture.subscriptions, 1, -1 do
                if fixture.subscriptions[index] == callback then
                    table.remove(fixture.subscriptions, index)
                end
            end
        end,
        get_log_level = function() return 1 end,
        get_settings = fixture.settings.GetSettings,
        get_client_time = function() return 123456 end,
        buffer_log = buffer_runtime.BufferLog,
        send_entry = function(entry)
            table.insert(fixture.forwarded, entry)
        end,
    })
    fixture.capture.StartCapture()

    ---🟧 Client
    ---Disposes this fixture's timers, buffer entries and capture subscription.
    function fixture.Dispose()
        local failures = {}
        local capture_ok, capture_error = pcall(fixture.capture.StopCapture)
        if not capture_ok then table.insert(failures, tostring(capture_error)) end
        local buffer_ok, buffer_error = pcall(fixture.buffer.StopFlushTimer)
        if not buffer_ok then table.insert(failures, tostring(buffer_error)) end
        if #failures > 0 then error(table.concat(failures, "; "), 0) end
    end

    return fixture
end

return {
    WithCapturedCallRemote = WithCapturedCallRemote,
    FindCaptured = FindCaptured,
    CountCaptured = CountCaptured,
    WithCapturedWarns = WithCapturedWarns,
    NewOwnedClientFixture = NewOwnedClientFixture,
}
