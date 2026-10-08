-- Shared/Config.lua
-- Settings model and accessors for the ClogsBridge package.

---🟨 Shared
---Runtime settings for the bridge.
---@class ClogsBridgeSettings
---@field Enabled boolean Master switch (default true)
---@field PrintToConsole boolean Print received logs to server console (default true)
---@field StoreToFile boolean Write received logs to per-client files (default true)
---@field BaseDirectory string Root directory for log files (default "clogs")
---@field MinLogType string|nil Minimum log type forwarded; resolved on the client when nil (default nil)
---@field LogTypes string[]|nil Explicit set of log types to forward; overrides MinLogType when set (default nil)
---@field StoreMode string Storage mode: "sync" writes immediately, "async" batches on a flush timer (default "async")
---@field BufferEnabled boolean Buffer logs before forwarding (default true)
---@field FlushIntervalMs integer Periodic flush interval in ms (default 250)
---@field StackIdentical boolean Stack consecutive identical logs with a multiplier (default true)
---@field BufferMaxEntries integer Force a flush when the buffer reaches this size; never drop (default 256)
---@field RateLimitEnabled boolean Enable server-side processing rate limit (default true)
---@field MaxLogsPerSecond integer Max processed logs per player per second (default 200)
---@field GlobalMaxLogsPerSecond integer|nil Optional global cap across all players (default nil = disabled)
---@field RateLimitReport boolean Emit per-window rate-limit drop reports to the console (default false)
local ClogsBridgeSettings = {}

---🟨 Shared
---Known setting names (used to accept nil values for optional settings).
---@type string[]
local KNOWN_SETTINGS = {
    "Enabled", "PrintToConsole", "StoreToFile", "BaseDirectory",
    "MinLogType", "LogTypes", "StoreMode",
    "BufferEnabled", "FlushIntervalMs", "StackIdentical", "BufferMaxEntries",
    "RateLimitEnabled", "MaxLogsPerSecond", "GlobalMaxLogsPerSecond",
    "RateLimitReport",
}

---🟨 Shared
---Returns whether a setting name is known.
---@param name string
---@return boolean known
local function IsKnownSetting(name)
    for _, known_name in ipairs(KNOWN_SETTINGS) do
        if known_name == name then
            return true
        end
    end
    return false
end

---🟨 Shared
---Builds the default settings table.
---@return ClogsBridgeSettings settings
function ClogsBridge.BuildDefaultSettings()
    return {
        Enabled = true,
        PrintToConsole = true,
        StoreToFile = true,
        BaseDirectory = "clogs",
        MinLogType = nil,
        LogTypes = nil,
        StoreMode = "async",
        BufferEnabled = true,
        FlushIntervalMs = 250,
        StackIdentical = true,
        BufferMaxEntries = 256,
        RateLimitEnabled = true,
        MaxLogsPerSecond = 200,
        GlobalMaxLogsPerSecond = nil,
        RateLimitReport = false,
    }
end

---🟨 Shared
---Client-consumed settings replicated to clients on `clogs set` and on join.
---@type string[]
local CLIENT_SETTINGS = {
    "Enabled", "MinLogType", "LogTypes",
    "BufferEnabled", "FlushIntervalMs", "StackIdentical", "BufferMaxEntries",
}

---🟨 Shared
---Returns whether a setting is consumed on the client and must be synced to it.
---@param name string Setting name
---@return boolean is_client_setting
function ClogsBridge.IsClientSetting(name)
    for _, client_name in ipairs(CLIENT_SETTINGS) do
        if client_name == name then
            return true
        end
    end
    return false
end

local settings = ClogsBridge.BuildDefaultSettings()

---🟨 Shared
---Returns whether a setting is a boolean-toggle setting.
---@param name string Setting name
---@return boolean is_boolean
local function IsBooleanSetting(name)
    return name == "Enabled" or name == "PrintToConsole" or name == "StoreToFile"
        or name == "BufferEnabled" or name == "StackIdentical"
        or name == "RateLimitEnabled" or name == "RateLimitReport"
end

---🟨 Shared
---Overrides a single setting by name. Rejects unknown names and invalid types.
---@param name string Setting name (e.g. "Enabled", "MinLogType", "BaseDirectory")
---@param value any New value
---@return boolean success
function ClogsBridge.SetSetting(name, value)
    if not IsKnownSetting(name) then
        Console.Warn(string.format("clogs: unknown setting '%s'", name))
        return false
    end
    if IsBooleanSetting(name) and type(value) ~= "boolean" then
        Console.Warn(string.format("clogs: setting '%s' expects a boolean", name))
        return false
    end
    if name == "BaseDirectory" and type(value) ~= "string" then
        Console.Warn("clogs: setting 'BaseDirectory' expects a string")
        return false
    end
    if name == "MinLogType" and value ~= nil and type(value) ~= "string" then
        Console.Warn("clogs: setting 'MinLogType' expects a string or nil")
        return false
    end
    if name == "LogTypes" and value ~= nil and type(value) ~= "table" then
        Console.Warn("clogs: setting 'LogTypes' expects a list of strings or nil")
        return false
    end
    if name == "LogTypes" and value then
        for _, log_type in ipairs(value) do
            if type(log_type) ~= "string" then
                Console.Warn("clogs: setting 'LogTypes' expects a list of strings")
                return false
            end
        end
    end
    if name == "StoreMode" and value ~= "async" and value ~= "sync" then
        Console.Warn("clogs: setting 'StoreMode' expects \"async\" or \"sync\"")
        return false
    end
    if (name == "FlushIntervalMs" or name == "BufferMaxEntries")
        and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
        Console.Warn(string.format("clogs: setting '%s' expects a positive integer", name))
        return false
    end
    if name == "MaxLogsPerSecond"
        and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
        Console.Warn("clogs: setting 'MaxLogsPerSecond' expects a positive integer")
        return false
    end
    if name == "GlobalMaxLogsPerSecond"
        and value ~= nil
        and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
        Console.Warn("clogs: setting 'GlobalMaxLogsPerSecond' expects a positive integer or nil")
        return false
    end
    settings[name] = value
    if name == "FlushIntervalMs" and ClogsBridge.RestartFlushTimer then
        ClogsBridge.RestartFlushTimer()
    end
    if name == "BufferEnabled" and ClogsBridge.OnBufferEnabledChanged then
        ClogsBridge.OnBufferEnabledChanged(value)
    end
    return true
end

---🟨 Shared
---Bulk-set multiple settings. Returns which keys failed validation.
---@param partial table<string, any>|nil Partial settings table
---@return table result { success = boolean, rejected = string[] }
function ClogsBridge.SetSettings(partial)
    if type(partial) ~= "table" then
        Console.Warn("clogs: SetSettings expects a table")
        return { success = false, rejected = {} }
    end
    local rejected = {}
    for name, value in pairs(partial) do
        if not ClogsBridge.SetSetting(name, value) then
            table.insert(rejected, name)
        end
    end
    return { success = (#rejected == 0), rejected = rejected }
end

---🟨 Shared
---Returns a shallow copy of the current settings table.
---@return ClogsBridgeSettings settings
function ClogsBridge.GetSettings()
    local copy = {}
    for key, value in pairs(settings) do
        copy[key] = value
    end
    return copy
end

---🟨 Shared
---Resets runtime settings back to their default values.
---@return ClogsBridgeSettings settings
function ClogsBridge.ResetSettings()
    local old_buffer_enabled = settings.BufferEnabled
    local old_flush_interval = settings.FlushIntervalMs

    settings = ClogsBridge.BuildDefaultSettings()

    local buffer_enabled_changed = (old_buffer_enabled ~= settings.BufferEnabled)
    local flush_interval_changed = (old_flush_interval ~= settings.FlushIntervalMs)

    if buffer_enabled_changed and ClogsBridge.OnBufferEnabledChanged then
        ClogsBridge.OnBufferEnabledChanged(settings.BufferEnabled)
    elseif flush_interval_changed and ClogsBridge.RestartFlushTimer then
        ClogsBridge.RestartFlushTimer()
    end

    return ClogsBridge.GetSettings()
end

---🟨 Shared
---Reads a single setting by name.
---@param name string Setting name
---@return any value
function ClogsBridge.GetSetting(name)
    return settings[name]
end

---🟨 Shared
---Shortcut to enable or disable the whole bridge.
---@param enabled boolean
---@return boolean success
function ClogsBridge.SetEnabled(enabled)
    return ClogsBridge.SetSetting("Enabled", enabled)
end

---🟨 Shared
---Returns whether the bridge is currently enabled.
---@return boolean enabled
function ClogsBridge.IsEnabled()
    return settings.Enabled == true
end
