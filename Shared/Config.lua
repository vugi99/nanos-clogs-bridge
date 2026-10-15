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
---@field LogTypes string[]|nil Explicit set of log types to forward; overrides MinLogType when set
---@field StoreMode string Storage mode: "sync" writes immediately, "async" batches on a flush timer
---@field BufferEnabled boolean Buffer logs before forwarding (default true)
---@field FlushIntervalMs integer Periodic flush interval in ms (default 250)
---@field StackIdentical boolean Stack consecutive identical logs with a multiplier (default true)
---@field BufferMaxEntries integer Force a flush when the buffer reaches this size; never drop (default 256)
---@field RateLimitEnabled boolean Enable server-side processing rate limit (default true)
---@field MaxLogsPerSecond integer Max processed logs per player per second (default 200)
---@field GlobalMaxLogsPerSecond integer|nil Optional global cap across all players
---@field RateLimitReport boolean Emit per-window rate-limit drop reports to the console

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
---Client-consumed settings replicated to clients on `clogs set` and on join.
---@type string[]
local CLIENT_SETTINGS = {
    "Enabled", "MinLogType", "LogTypes",
    "BufferEnabled", "FlushIntervalMs", "StackIdentical", "BufferMaxEntries",
}

---🟨 Shared
---Copies a setting value without sharing the mutable LogTypes list.
---@param value any
---@return any copy
local function CopyValue(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, item in pairs(value) do
        copy[key] = item
    end
    return copy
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
---Returns whether a setting is consumed on the client and must be synced to it.
---@param name string Setting name
---@return boolean is_client_setting
function ClogsBridge.IsClientSetting(name)
    for _, client_name in ipairs(CLIENT_SETTINGS) do
        if name == client_name then return true end
    end
    return false
end

---🟨 Shared
---Creates an independent settings model for fixtures and owned runtimes.
---When hooks are omitted, transitions use the live ClogsBridge lifecycle hooks.
---@class ClogsSettingsRuntime
---@field SetSetting fun(name: string, value: any): boolean
---@field SetSettings fun(partial: table<string, any>|nil): table
---@field GetSettings fun(): ClogsBridgeSettings
---@field GetSetting fun(name: string): any
---@field ResetSettings fun(): ClogsBridgeSettings
---@field SetEnabled fun(enabled: boolean): boolean
---@field IsEnabled fun(): boolean
---@param hooks? table<string, function> Optional warning and lifecycle callbacks
---@return ClogsSettingsRuntime runtime Settings operations bound to an independent value table
function ClogsBridge.NewSettingsRuntime(hooks)
    local settings = ClogsBridge.BuildDefaultSettings()
    local runtime = {}

    ---🟨 Shared
    ---Returns whether a setting name is valid.
    ---@param name string
    ---@return boolean known
    local function IsKnownSetting(name)
        for _, known_name in ipairs(KNOWN_SETTINGS) do
            if name == known_name then return true end
        end
        return false
    end

    ---🟨 Shared
    ---Reports a validation warning through the selected owner.
    ---@param message string
    local function Warn(message)
        if hooks then
            if hooks.warn then hooks.warn(message) end
        else
            Console.Warn(message)
        end
    end

    ---🟨 Shared
    ---Applies the setting-change callback belonging to this owner.
    ---@param name string
    ---@param value any
    local function NotifyChange(name, value)
        if hooks then
            if name == "BufferEnabled" and hooks.on_buffer_enabled_changed then
                hooks.on_buffer_enabled_changed(value)
            elseif name == "FlushIntervalMs" and hooks.restart_flush_timer then
                hooks.restart_flush_timer()
            end
            return
        end

        if name == "BufferEnabled" and ClogsBridge.OnBufferEnabledChanged then
            ClogsBridge.OnBufferEnabledChanged(value)
        elseif name == "FlushIntervalMs" and ClogsBridge.RestartFlushTimer then
            ClogsBridge.RestartFlushTimer()
        end
    end

    ---🟨 Shared
    ---Overrides a setting after validating its name and value.
    ---@param name string Setting name
    ---@param value any New value
    ---@return boolean success
    function runtime.SetSetting(name, value)
        if not IsKnownSetting(name) then
            Warn(string.format("clogs: unknown setting '%s'", name))
            return false
        end
        if (name == "Enabled" or name == "PrintToConsole" or name == "StoreToFile"
                or name == "BufferEnabled" or name == "StackIdentical"
                or name == "RateLimitEnabled" or name == "RateLimitReport")
            and type(value) ~= "boolean" then
            Warn(string.format("clogs: setting '%s' expects a boolean", name))
            return false
        end
        if name == "BaseDirectory" and type(value) ~= "string" then
            Warn("clogs: setting 'BaseDirectory' expects a string")
            return false
        end
        if name == "MinLogType" and value ~= nil and type(value) ~= "string" then
            Warn("clogs: setting 'MinLogType' expects a string or nil")
            return false
        end
        if name == "LogTypes" and value ~= nil and type(value) ~= "table" then
            Warn("clogs: setting 'LogTypes' expects a list of strings or nil")
            return false
        end
        if name == "LogTypes" and value then
            for _, log_type in ipairs(value) do
                if type(log_type) ~= "string" then
                    Warn("clogs: setting 'LogTypes' expects a list of strings")
                    return false
                end
            end
        end
        if name == "StoreMode" and value ~= "async" and value ~= "sync" then
            Warn('clogs: setting \'StoreMode\' expects "async" or "sync"')
            return false
        end
        if (name == "FlushIntervalMs" or name == "BufferMaxEntries")
            and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
            Warn(string.format("clogs: setting '%s' expects a positive integer", name))
            return false
        end
        if name == "MaxLogsPerSecond"
            and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
            Warn("clogs: setting 'MaxLogsPerSecond' expects a positive integer")
            return false
        end
        if name == "GlobalMaxLogsPerSecond" and value ~= nil
            and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
            Warn("clogs: setting 'GlobalMaxLogsPerSecond' expects a positive integer or nil")
            return false
        end

        settings[name] = CopyValue(value)
        NotifyChange(name, value)
        return true
    end

    ---🟨 Shared
    ---Bulk-sets values and reports rejected keys.
    ---@param partial table<string, any>|nil Partial settings table
    ---@return table result { success = boolean, rejected = string[] }
    function runtime.SetSettings(partial)
        if type(partial) ~= "table" then
            Warn("clogs: SetSettings expects a table")
            return { success = false, rejected = {} }
        end
        local rejected = {}
        for name, value in pairs(partial) do
            if not runtime.SetSetting(name, value) then
                table.insert(rejected, name)
            end
        end
        return { success = (#rejected == 0), rejected = rejected }
    end

    ---🟨 Shared
    ---Returns a detached settings snapshot, including a detached LogTypes list.
    ---@return ClogsBridgeSettings settings
    function runtime.GetSettings()
        local copy = {}
        for key, value in pairs(settings) do
            copy[key] = CopyValue(value)
        end
        return copy
    end

    ---🟨 Shared
    ---Reads one setting, copying mutable list values.
    ---@param name string Setting name
    ---@return any value
    function runtime.GetSetting(name)
        return CopyValue(settings[name])
    end

    ---🟨 Shared
    ---Restores this model's default settings and notifies owned lifecycle hooks.
    ---@return ClogsBridgeSettings settings
    function runtime.ResetSettings()
        local old_buffer_enabled = settings.BufferEnabled
        local old_flush_interval = settings.FlushIntervalMs
        settings = ClogsBridge.BuildDefaultSettings()

        if old_buffer_enabled ~= settings.BufferEnabled then
            NotifyChange("BufferEnabled", settings.BufferEnabled)
        elseif old_flush_interval ~= settings.FlushIntervalMs then
            NotifyChange("FlushIntervalMs", settings.FlushIntervalMs)
        end
        return runtime.GetSettings()
    end

    ---🟨 Shared
    ---Sets whether this model's bridge is enabled.
    ---@param enabled boolean
    ---@return boolean success
    function runtime.SetEnabled(enabled)
        return runtime.SetSetting("Enabled", enabled)
    end

    ---🟨 Shared
    ---Returns whether this model's bridge is enabled.
    ---@return boolean enabled
    function runtime.IsEnabled()
        return settings.Enabled == true
    end

    return runtime
end

local settings_runtime = ClogsBridge.NewSettingsRuntime()

---🟨 Shared
---Overrides a single setting by name.
---@param name string Setting name
---@param value any New value
---@return boolean success
function ClogsBridge.SetSetting(name, value)
    return settings_runtime.SetSetting(name, value)
end

---🟨 Shared
---Bulk-set multiple settings. Returns which keys failed validation.
---@param partial table<string, any>|nil Partial settings table
---@return table result { success = boolean, rejected = string[] }
function ClogsBridge.SetSettings(partial)
    return settings_runtime.SetSettings(partial)
end

---🟨 Shared
---Returns a shallow copy of current settings with detached mutable lists.
---@return ClogsBridgeSettings settings
function ClogsBridge.GetSettings()
    return settings_runtime.GetSettings()
end

---🟨 Shared
---Resets runtime settings back to their default values.
---@return ClogsBridgeSettings settings
function ClogsBridge.ResetSettings()
    return settings_runtime.ResetSettings()
end

---🟨 Shared
---Reads a single setting by name.
---@param name string
---@return any value
function ClogsBridge.GetSetting(name)
    return settings_runtime.GetSetting(name)
end

---🟨 Shared
---Shortcut to enable or disable the whole bridge.
---@param enabled boolean
---@return boolean success
function ClogsBridge.SetEnabled(enabled)
    return settings_runtime.SetEnabled(enabled)
end

---🟨 Shared
---Returns whether the bridge is currently enabled.
---@return boolean enabled
function ClogsBridge.IsEnabled()
    return settings_runtime.IsEnabled()
end
