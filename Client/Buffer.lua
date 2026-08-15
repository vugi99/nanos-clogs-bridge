-- Client/Buffer.lua
-- Client-side buffering: batches forwarded entries, stacks identical logs,
-- never drops, flushes on a periodic timer or on demand.

---🟧 Client
---Buffered entries awaiting forwarding.
---@type ClogsLogEntry[]
local buffer = {}

---🟧 Client
---Id of the periodic flush interval, nil when stopped.
---@type integer|nil
local flush_timer_id = nil

---🟧 Client
---Enqueues an entry into the buffer (stacking when enabled); forces a flush
---when the buffer reaches BufferMaxEntries (never drops).
---@param entry ClogsLogEntry Entry with Count = 1
function ClogsBridge.BufferLog(entry)
    if ClogsBridge.BufferAtCapacity(buffer, ClogsBridge.GetSetting("BufferMaxEntries")) then
        ClogsBridge.FlushBuffer()
    end
    ClogsBridge.BufferPush(buffer, entry, ClogsBridge.GetSetting("StackIdentical"))
end

---🟧 Client
---Drains the buffer and forwards every queued entry to the server.
function ClogsBridge.FlushBuffer()
    if #buffer == 0 then return end

    local to_send = buffer
    buffer = {}

    for _, entry in ipairs(to_send) do
        Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
    end
end

---🟧 Client
---Public API alias for a manual flush.
function ClogsBridge.Flush()
    ClogsBridge.FlushBuffer()
end

---🟧 Client
---Starts the periodic flush interval (idempotent; re-reads FlushIntervalMs).
function ClogsBridge.StartFlushTimer()
    if flush_timer_id then return end
    flush_timer_id = Timer.SetInterval(ClogsBridge.FlushBuffer, ClogsBridge.GetSetting("FlushIntervalMs"))
end

---🟧 Client
---Stops the periodic flush interval and flushes any pending entries.
function ClogsBridge.StopFlushTimer()
    if flush_timer_id then
        Timer.ClearInterval(flush_timer_id)
        flush_timer_id = nil
    end
    ClogsBridge.FlushBuffer()
end

---🟧 Client
---Restarts the periodic flush interval with the current FlushIntervalMs.
function ClogsBridge.RestartFlushTimer()
    if not flush_timer_id then return end
    Timer.ClearInterval(flush_timer_id)
    flush_timer_id = Timer.SetInterval(ClogsBridge.FlushBuffer, ClogsBridge.GetSetting("FlushIntervalMs"))
end

---🟧 Client
---Runtime hook: toggling BufferEnabled off flushes pending entries first.
---@param enabled boolean New BufferEnabled value
function ClogsBridge.OnBufferEnabledChanged(enabled)
    if not enabled then
        ClogsBridge.StopFlushTimer()
    else
        ClogsBridge.StartFlushTimer()
    end
end
