-- Client/Capture.lua
-- LogEntry capture, filtering and forwarding for ClogsBridge.

---🟧 Client
---Creates an owned capture runtime with explicit lifecycle dependencies.
---@class ClogsCaptureRuntime
---@field IsCapturing fun(): boolean
---@field SetCapturing fun(capturing: boolean)
---@field ResolveDefaultMinType fun(): string|nil
---@field StartCapture fun()
---@field StopCapture fun()
---@field HandleLogEntry fun(text: string, log_type: LogType)
---@param dependencies table Runtime dependencies and optional test callbacks
---@return ClogsCaptureRuntime runtime Capture and re-entrancy operations
function ClogsBridge.NewCaptureRuntime(dependencies)
    dependencies = dependencies or {}
    local is_capturing = false
    local pending_message = nil
    local guard_timer_id = nil
    local guard_generation = 0
    local is_subscribed = false
    local cached_level = nil
    local cached_min_type = nil
    local runtime = {}

    ---🟧 Client
    ---Returns whether this runtime currently holds its re-entrancy guard.
    ---@return boolean capturing
    function runtime.IsCapturing()
        return is_capturing
    end

    ---🟧 Client
    ---Sets this runtime's re-entrancy guard state.
    ---@param capturing boolean
    function runtime.SetCapturing(capturing)
        is_capturing = capturing
    end

    ---🟧 Client
    ---Schedules a backstop that releases a guard if its warning event is absent.
    local function ScheduleGuardBackstop()
        if guard_timer_id then
            dependencies.timer.ClearTimeout(guard_timer_id)
        end
        guard_generation = guard_generation + 1
        local scheduled_generation = guard_generation
        guard_timer_id = dependencies.timer.SetTimeout(function()
            if scheduled_generation ~= guard_generation then return end
            guard_timer_id = nil
            is_capturing = false
            pending_message = nil
        end, 2000)
    end

    ---🟧 Client
    ---Emits an owned bridge warning while suppressing self-capture.
    ---@param message string
    local function BridgeWarn(message)
        is_capturing = true
        pending_message = message
        dependencies.warn(message)
        ScheduleGuardBackstop()
    end

    ---🟧 Client
    ---Resolves and caches the default filter from the current client log level.
    ---@return string|nil min_type
    local function ResolveDefaultMinType()
        local level = dependencies.get_log_level()
        if level == cached_level then return cached_min_type end
        cached_level = level
        cached_min_type = ClogsBridge.LogTypeFromLevel(level)
        return cached_min_type
    end

    ---🟧 Client
    ---Returns the default filter resolved from this runtime's client log level.
    ---@return string|nil min_type
    function runtime.ResolveDefaultMinType()
        return ResolveDefaultMinType()
    end

    ---🟧 Client
    ---Subscribes this runtime to LogEntry once.
    function runtime.StartCapture()
        if is_subscribed then
            BridgeWarn("clogs: capture already started; ignoring duplicate StartCapture.")
            return
        end
        is_subscribed = true
        dependencies.subscribe(runtime.HandleLogEntry)
    end

    ---🟧 Client
    ---Releases this runtime's timer, pending warning and LogEntry subscription.
    function runtime.StopCapture()
        guard_generation = guard_generation + 1
        local failures = {}
        if guard_timer_id then
            local ok, err = pcall(dependencies.timer.ClearTimeout, guard_timer_id)
            if not ok then table.insert(failures, tostring(err)) end
            guard_timer_id = nil
        end
        pending_message = nil
        is_capturing = false
        if is_subscribed then
            local ok, err = pcall(dependencies.unsubscribe, runtime.HandleLogEntry)
            if not ok then table.insert(failures, tostring(err)) end
            is_subscribed = false
        end
        if #failures > 0 then error(table.concat(failures, "; "), 0) end
    end

    ---🟧 Client
    ---Handles a single engine log entry.
    ---@param text string Log message
    ---@param log_type LogType Engine log type
    function runtime.HandleLogEntry(text, log_type)
        if is_capturing then
            if pending_message and text:find(pending_message, 1, true) then
                pending_message = nil
                is_capturing = false
                guard_generation = guard_generation + 1
                if guard_timer_id then
                    pcall(dependencies.timer.ClearTimeout, guard_timer_id)
                    guard_timer_id = nil
                end
            end
            return
        end
        if pending_message and text:find(pending_message, 1, true) then
            pending_message = nil
            return
        end

        local settings = dependencies.get_settings()
        local min_type = ResolveDefaultMinType()
        if not ClogsBridge.ShouldForward(log_type, settings, min_type) then return end

        local entry = {
            Text = text,
            Type = ClogsBridge.LogTypeName(log_type),
            ClientTime = dependencies.get_client_time(),
            Count = 1,
        }
        if settings.BufferEnabled then
            dependencies.buffer_log(entry)
        else
            dependencies.send_entry(entry)
        end
    end

    return runtime
end

local capture_runtime = ClogsBridge.NewCaptureRuntime({
    timer = Timer,
    warn = function(message) Console.Warn(message) end,
    subscribe = function(callback) Console.Subscribe("LogEntry", callback) end,
    unsubscribe = function(callback) Console.Unsubscribe("LogEntry", callback) end,
    get_log_level = function() return Client.GetLogLevel() end,
    get_settings = ClogsBridge.GetSettings,
    get_client_time = function() return Client.GetTime() end,
    buffer_log = ClogsBridge.BufferLog,
    send_entry = function(entry)
        Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
    end,
})

---🟧 Client
---Whether the live bridge is currently emitting its own log output.
---@return boolean capturing
function ClogsBridge.IsCapturing()
    return capture_runtime.IsCapturing()
end

---🟧 Client
---Sets the live bridge's re-entrancy guard state.
---@param capturing boolean
function ClogsBridge.SetCapturing(capturing)
    return capture_runtime.SetCapturing(capturing)
end

---🟧 Client
---Returns the default filter resolved from the live client log level.
---@return string|nil min_type
function ClogsBridge.ResolveDefaultMinType()
    return capture_runtime.ResolveDefaultMinType()
end

---🟧 Client
---Subscribes the live bridge to the engine LogEntry event.
function ClogsBridge.StartCapture()
    return capture_runtime.StartCapture()
end

---🟧 Client
---Handles an engine log entry through the live bridge.
---@param text string
---@param log_type LogType
function ClogsBridge.HandleLogEntry(text, log_type)
    return capture_runtime.HandleLogEntry(text, log_type)
end

Package.Subscribe("Unload", function()
    ClogsBridge.StopFlushTimer()
    capture_runtime.StopCapture()
end)
