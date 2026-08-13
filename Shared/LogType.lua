-- Shared/LogType.lua
-- LogType name/severity mapping and pure filtering helpers for ClogsBridge.

---🟨 Shared
---Canonical log type names matching the engine LogType enum.
---@alias ClogsLogType
---| `"Display"` | `"Warning"` | `"Error"` | `"Debug"` | `"Verbose"`
---| `"Scripting"` | `"ScriptingWarn"` | `"ScriptingError"`
---| `"Chat"` | `"WebUI"` | `"Success"` | `"Fatal"`

---🟨 Shared
---Maps engine LogType enum values to canonical names.
---@type table<LogType, string>
local LOG_TYPE_NAMES = {
    [LogType.Display] = "Display",
    [LogType.Warning] = "Warning",
    [LogType.Error] = "Error",
    [LogType.Debug] = "Debug",
    [LogType.Verbose] = "Verbose",
    [LogType.Scripting] = "Scripting",
    [LogType.ScriptingWarn] = "ScriptingWarn",
    [LogType.ScriptingError] = "ScriptingError",
    [LogType.Chat] = "Chat",
    [LogType.WebUI] = "WebUI",
    [LogType.Success] = "Success",
    [LogType.Fatal] = "Fatal",
}

-- Ordered severity (lowest -> highest). Tied types share the same index:
-- {Warning, ScriptingWarn} and {Error, ScriptingError} are equal severity.
---🟨 Shared
---Severity index per canonical name.
---@type table<string, integer>
local LOG_TYPE_SEVERITY = {
    Verbose = 1, Debug = 2, Display = 3, Scripting = 4,
    Chat = 5, WebUI = 6, Success = 7,
    Warning = 8, ScriptingWarn = 8,
    Error = 9, ScriptingError = 9,
    Fatal = 10,
}

---🟨 Shared
---Resolves a canonical name from an engine LogType value or a string.
---@param log_type string|LogType Canonical name or engine LogType value
---@return string name Canonical name (falls back to "Display")
local function ResolveName(log_type)
    if type(log_type) == "string" then
        return log_type
    end
    return LOG_TYPE_NAMES[log_type] or "Display"
end

---🟨 Shared
---Converts an engine LogType enum value (integer) to a canonical name.
---@param log_type LogType Engine log type
---@return string name Canonical name
function ClogsBridge.LogTypeName(log_type)
    return LOG_TYPE_NAMES[log_type] or "Display"
end

---🟨 Shared
---Returns the ordered severity index for a canonical name or engine value.
---@param log_type string|LogType Canonical name or engine LogType value
---@return integer severity
function ClogsBridge.LogTypeSeverity(log_type)
    return LOG_TYPE_SEVERITY[ResolveName(log_type)] or 1
end

---🟨 Shared
---Returns true if the given type is in the explicit set.
---@param log_type string|LogType Canonical name or engine LogType value
---@param log_types string[] Explicit type set
---@return boolean present
function ClogsBridge.LogTypeInSet(log_type, log_types)
    local name = ResolveName(log_type)
    for _, entry in ipairs(log_types) do
        if entry == name then
            return true
        end
    end
    return false
end

---🟨 Shared
---Maps a client console log level (1=normal, 2=debug, 3=verbose) to a canonical min type.
---@param level integer Client log level
---@return string|nil name Canonical name, or nil for unrecognized levels
function ClogsBridge.LogTypeFromLevel(level)
    if level == 1 then return "Display" end
    if level == 2 then return "Debug" end
    if level == 3 then return "Verbose" end
    return nil
end

---🟨 Shared
---Pure decision for whether a log should be forwarded.
---Fails open (returns true) when no minimum type can be resolved, so a
---misconfigured client level never silently drops all logs.
---@param log_type LogType Engine log type
---@param settings ClogsBridgeSettings Current settings
---@param resolved_min_type string|nil Client-resolved minimum type (nil when client could not resolve)
---@return boolean should_forward
function ClogsBridge.ShouldForward(log_type, settings, resolved_min_type)
    if settings.Enabled == false then return false end

    if settings.LogTypes then
        return ClogsBridge.LogTypeInSet(log_type, settings.LogTypes)
    end

    local min_type = settings.MinLogType or resolved_min_type
    if not min_type then return true end -- fail-open

    return ClogsBridge.LogTypeSeverity(log_type) >= ClogsBridge.LogTypeSeverity(min_type)
end
