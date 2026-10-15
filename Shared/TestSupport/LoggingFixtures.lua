-- Shared/TestSupport/LoggingFixtures.lua
-- Owned setup and protected cleanup helpers for Collider logging fixtures.

local SETTINGS = {
    "Enabled", "PrintToConsole", "StoreToFile", "BaseDirectory",
    "MinLogType", "LogTypes", "StoreMode", "BufferEnabled",
    "FlushIntervalMs", "StackIdentical", "BufferMaxEntries",
    "RateLimitEnabled", "MaxLogsPerSecond", "GlobalMaxLogsPerSecond",
    "RateLimitReport",
}

---🟨 Shared
---Copies mutable setting values so fixture snapshots do not alias LogTypes.
---@param value any
---@return any copy
local function CopyValue(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, item in pairs(value) do copy[key] = item end
    return copy
end

---🟨 Shared
---Captures every known setting, including optional keys whose value is nil.
---@param settings_api table Settings API
---@return table snapshot
local function CaptureSettings(settings_api)
    local current = settings_api.GetSettings()
    local snapshot = {}
    for _, name in ipairs(SETTINGS) do
        snapshot[name] = CopyValue(current[name])
    end
    return snapshot
end

---🟨 Shared
---Applies every known setting and continues after individual cleanup errors.
---@param settings_api table Settings API
---@param values table<string, any> Values to apply
local function ApplySettings(settings_api, values)
    local failures = {}
    for _, name in ipairs(SETTINGS) do
        local ok, result = pcall(settings_api.SetSetting, name, CopyValue(values[name]))
        if not ok then
            table.insert(failures, name .. ": " .. tostring(result))
        elseif result ~= true then
            table.insert(failures, name .. ": rejected")
        end
    end
    if #failures > 0 then
        error("setting fixture cleanup failed: " .. table.concat(failures, "; "), 2)
    end
end

---🟨 Shared
---Restores an exact snapshot, including absent optional values and detached lists.
---@param settings_api table Settings API
---@param snapshot table Captured settings
local function RestoreSettings(settings_api, snapshot)
    ApplySettings(settings_api, snapshot)
end

---🟨 Shared
---Runs a callback with deterministic defaults and restores exact pre-state on every exit.
---@param settings_api table Settings API
---@param fn fun()
local function WithLoggingSettings(settings_api, fn)
    local snapshot = CaptureSettings(settings_api)
    local ok, result = pcall(function()
        ApplySettings(settings_api, ClogsBridge.BuildDefaultSettings())
        fn()
    end)
    local cleanup_ok, cleanup_error = pcall(RestoreSettings, settings_api, snapshot)
    if not ok then error(result, 0) end
    if not cleanup_ok then error(cleanup_error, 0) end
end

---🟨 Shared
---Registers per-spec exact settings capture, deterministic defaults and restoration.
---@param settings_api table Settings API
local function RegisterLoggingSettingsHooks(settings_api)
    local snapshot = nil
    Collider.before(function()
        snapshot = CaptureSettings(settings_api)
        ApplySettings(settings_api, ClogsBridge.BuildDefaultSettings())
    end)
    Collider.after(function()
        if not snapshot then return end
        local owned_snapshot = snapshot
        snapshot = nil
        RestoreSettings(settings_api, owned_snapshot)
    end)
end

return {
    CaptureSettings = CaptureSettings,
    ApplySettings = ApplySettings,
    RestoreSettings = RestoreSettings,
    WithLoggingSettings = WithLoggingSettings,
    RegisterLoggingSettingsHooks = RegisterLoggingSettingsHooks,
}
