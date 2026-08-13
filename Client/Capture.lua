-- Client/Capture.lua
-- LogEntry capture, filtering and forwarding for ClogsBridge.

---🟧 Client
---Whether the bridge is currently emitting its own log output (re-entrancy guard).
---@type boolean
local is_capturing = false

---🟧 Client
---Whether the LogEntry subscription is already active (single subscription guard).
---@type boolean
local is_subscribed = false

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
---Emits a bridge warning while suppressing self-capture.
---@param message string
local function BridgeWarn(message)
    is_capturing = true
    Console.Warn(message)
    is_capturing = false
end

---🟧 Client
---Maps the client console log level to the nearest canonical min type.
---@return string|nil min_type Canonical name, or nil if the level is unresolvable
function ClogsBridge.ResolveDefaultMinType()
    return ClogsBridge.LogTypeFromLevel(Client.GetLogLevel())
end

---🟧 Client
---Subscribes to the LogEntry event (idempotent: warns and no-ops on re-subscribe).
function ClogsBridge.StartCapture()
    if is_subscribed then
        BridgeWarn("clogs: capture already started; ignoring duplicate StartCapture.")
        return
    end
    is_subscribed = true
    Events.Subscribe("LogEntry", ClogsBridge.HandleLogEntry)
end

---🟧 Client
---Handles a single engine log entry.
---@param text string Log message
---@param log_type LogType Engine log type
function ClogsBridge.HandleLogEntry(text, log_type)
    if is_capturing then return end

    local settings = ClogsBridge.GetSettings()
    local min_type = ClogsBridge.ResolveDefaultMinType()
    if not ClogsBridge.ShouldForward(log_type, settings, min_type) then return end

    local entry = {
        Text = text,
        Type = ClogsBridge.LogTypeName(log_type),
        ClientTime = Client.GetTime(),
        Count = 1,
    }

    Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
end
