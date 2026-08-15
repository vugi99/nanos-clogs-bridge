-- Client/Capture.lua
-- LogEntry capture, filtering and forwarding for ClogsBridge.

---🟧 Client
---Whether the bridge is currently emitting its own log output (re-entrancy guard).
---@type boolean
local is_capturing = false

---🟧 Client
---Text of the bridge-originated message whose LogEntry is awaited to release
---the re-entrancy guard (nil when the guard is not held for a message).
---@type string|nil
local pending_message = nil

---🟧 Client
---Id of the guard backstop timer, nil when none is scheduled.
---@type integer|nil
local guard_timer_id = nil

---🟧 Client
---Whether the LogEntry subscription is already active (single subscription guard).
---@type boolean
local is_subscribed = false

---🟧 Client
---Cached client log level used by ResolveDefaultMinType.
---@type integer|nil
local cached_level = nil

---🟧 Client
---Cached resolved minimum type for the cached level.
---@type string|nil
local cached_min_type = nil

---🟧 Client
---Returns whether the bridge is currently emitting its own log output.
---@return boolean capturing
function ClogsBridge.IsCapturing()
    return is_capturing
end

---🟧 Client
---Sets the re-entrancy guard state around bridge-originated logging.
---@param capturing boolean
function ClogsBridge.SetCapturing(capturing)
    is_capturing = capturing
end

---🟧 Client
---Schedules the guard backstop: if the awaited LogEntry never arrives (e.g. the
---console output was suppressed), the guard still releases. The window is
---generous because LogEntry delivery can be delayed while the client processes
---a long synchronous block (e.g. a test session); in normal operation the
---matching entry releases the guard almost immediately.
local function ScheduleGuardBackstop()
    if guard_timer_id then
        Timer.ClearTimeout(guard_timer_id)
    end
    guard_timer_id = Timer.SetTimeout(function()
        guard_timer_id = nil
        is_capturing = false
        pending_message = nil
    end, 2000)
end

---🟧 Client
---Emits a bridge warning while suppressing self-capture. The LogEntry event is
---delivered asynchronously (next tick) and can be delayed under client load, so
---the guard is released exactly when the awaited message arrives in
---HandleLogEntry, with a timer backstop as a safety net.
---@param message string
local function BridgeWarn(message)
    is_capturing = true
    pending_message = message
    Console.Warn(message)
    ScheduleGuardBackstop()
end

---🟧 Client
---Maps the client console log level to the nearest canonical min type (cached per level).
---@return string|nil min_type Canonical name, or nil if the level is unresolvable
function ClogsBridge.ResolveDefaultMinType()
    local level = Client.GetLogLevel()
    if level == cached_level then
        return cached_min_type
    end
    cached_level = level
    cached_min_type = ClogsBridge.LogTypeFromLevel(level)
    return cached_min_type
end

---🟧 Client
---Subscribes to the LogEntry event on the Console static class (idempotent:
---warns and no-ops on re-subscribe). Class events use `<Class>.Subscribe`,
---`Events.Subscribe` would only listen for custom events triggered by Events.Call.
function ClogsBridge.StartCapture()
    if is_subscribed then
        BridgeWarn("clogs: capture already started; ignoring duplicate StartCapture.")
        return
    end
    is_subscribed = true
    Console.Subscribe("LogEntry", ClogsBridge.HandleLogEntry)
end

---🟧 Client
---Handles a single engine log entry.
---@param text string Log message
---@param log_type LogType Engine log type
function ClogsBridge.HandleLogEntry(text, log_type)
    if is_capturing then
        -- Release the guard exactly when the awaited bridge message arrives;
        -- any other entry emitted while capturing is dropped (no re-capture).
        -- The LogEntry text carries the engine's console prefix, so the raw
        -- message matches as a substring.
        if pending_message and text:find(pending_message, 1, true) then
            pending_message = nil
            is_capturing = false
        end
        return
    end
    -- Guard not held (or already released), but a delayed LogEntry for a
    -- bridge message is still dropped by text match - this survives delivery
    -- delays longer than the guard window.
    if pending_message and text:find(pending_message, 1, true) then
        pending_message = nil
        return
    end

    local settings = ClogsBridge.GetSettings()
    local min_type = ClogsBridge.ResolveDefaultMinType()
    if not ClogsBridge.ShouldForward(log_type, settings, min_type) then return end

    local entry = {
        Text = text,
        Type = ClogsBridge.LogTypeName(log_type),
        ClientTime = Client.GetTime(),
        Count = 1,
    }

    if settings.BufferEnabled then
        ClogsBridge.BufferLog(entry)
    else
        Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
    end
end

---🟧 Client
---Unsubscribes the LogEntry listener on package unload to prevent
---double-subscription across `package reload all` (module locals reset, so
---StartCapture re-subscribes on the next load).
Package.Subscribe("Unload", function()
    ClogsBridge.StopFlushTimer()
    if is_subscribed then
        Console.Unsubscribe("LogEntry", ClogsBridge.HandleLogEntry)
        is_subscribed = false
    end
end)
