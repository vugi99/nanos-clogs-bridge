-- Client/Buffer.lua
-- Client-side buffering: batches forwarded entries, stacks identical logs,
-- never drops, and flushes on a periodic timer or on demand.

---🟧 Client
---Creates an owned buffer/timer runtime.
---@class ClogsBufferRuntime
---@field BufferLog fun(entry: ClogsLogEntry)
---@field FlushBuffer fun()
---@field Flush fun()
---@field StartFlushTimer fun()
---@field StopFlushTimer fun()
---@field RestartFlushTimer fun()
---@field OnBufferEnabledChanged fun(enabled: boolean)
---@field IsFlushTimerRunning fun(): boolean
---@param timer_api table Timer methods used by this runtime
---@param get_setting fun(name: string): any Setting reader
---@param send_entry fun(entry: ClogsLogEntry) Forwarding callback
---@return ClogsBufferRuntime runtime Owned buffer operations
function ClogsBridge.NewBufferRuntime(timer_api, get_setting, send_entry)
    local buffer = {}
    local flush_timer_id = nil
    local runtime = {}

    ---🟧 Client
    ---Enqueues an entry and flushes before adding one beyond capacity.
    ---@param entry ClogsLogEntry
    function runtime.BufferLog(entry)
        if ClogsBridge.BufferAtCapacity(buffer, get_setting("BufferMaxEntries")) then
            runtime.FlushBuffer()
        end
        ClogsBridge.BufferPush(buffer, entry, get_setting("StackIdentical"))
    end

    ---🟧 Client
    ---Drains this runtime's entries and forwards them in order.
    function runtime.FlushBuffer()
        if #buffer == 0 then return end

        local to_send = buffer
        buffer = {}
        for _, entry in ipairs(to_send) do
            send_entry(entry)
        end
    end

    ---🟧 Client
    ---Flushes this runtime's buffer.
    function runtime.Flush()
        runtime.FlushBuffer()
    end

    ---🟧 Client
    ---Starts this runtime's periodic flush interval, if stopped.
    function runtime.StartFlushTimer()
        if flush_timer_id then return end
        flush_timer_id = timer_api.SetInterval(
            runtime.FlushBuffer,
            get_setting("FlushIntervalMs"))
    end

    ---🟧 Client
    ---Stops this runtime's interval and flushes only its own entries.
    function runtime.StopFlushTimer()
        local failures = {}
        if flush_timer_id then
            local ok, err = pcall(timer_api.ClearInterval, flush_timer_id)
            if not ok then table.insert(failures, tostring(err)) end
            flush_timer_id = nil
        end
        local flush_ok, flush_error = pcall(runtime.FlushBuffer)
        if not flush_ok then table.insert(failures, tostring(flush_error)) end
        if #failures > 0 then error(table.concat(failures, "; "), 0) end
    end

    ---🟧 Client
    ---Restarts the interval with the current configured duration.
    function runtime.RestartFlushTimer()
        if not flush_timer_id then return end
        timer_api.ClearInterval(flush_timer_id)
        flush_timer_id = timer_api.SetInterval(
            runtime.FlushBuffer,
            get_setting("FlushIntervalMs"))
    end

    ---🟧 Client
    ---Applies the BufferEnabled transition to this runtime.
    ---@param enabled boolean
    function runtime.OnBufferEnabledChanged(enabled)
        if enabled then
            runtime.StartFlushTimer()
        else
            runtime.StopFlushTimer()
        end
    end

    ---🟧 Client
    ---Returns whether this runtime currently owns a periodic timer.
    ---@return boolean running
    function runtime.IsFlushTimerRunning()
        return flush_timer_id ~= nil
    end

    return runtime
end

local buffer_runtime = ClogsBridge.NewBufferRuntime(
    Timer,
    ClogsBridge.GetSetting,
    function(entry)
        Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
    end)

---🟧 Client
---Enqueues a forwarded entry in the live client buffer.
---@param entry ClogsLogEntry
function ClogsBridge.BufferLog(entry)
    return buffer_runtime.BufferLog(entry)
end

---🟧 Client
---Flushes entries from the live client buffer.
function ClogsBridge.FlushBuffer()
    return buffer_runtime.FlushBuffer()
end

---🟧 Client
---Public manual flush alias.
function ClogsBridge.Flush()
    return buffer_runtime.Flush()
end

---🟧 Client
---Starts the live periodic flush interval.
function ClogsBridge.StartFlushTimer()
    return buffer_runtime.StartFlushTimer()
end

---🟧 Client
---Stops the live periodic flush interval and flushes its entries.
function ClogsBridge.StopFlushTimer()
    return buffer_runtime.StopFlushTimer()
end

---🟧 Client
---Restarts the live periodic flush interval with the configured duration.
function ClogsBridge.RestartFlushTimer()
    return buffer_runtime.RestartFlushTimer()
end

---🟧 Client
---Applies a live BufferEnabled transition.
---@param enabled boolean
function ClogsBridge.OnBufferEnabledChanged(enabled)
    return buffer_runtime.OnBufferEnabledChanged(enabled)
end
