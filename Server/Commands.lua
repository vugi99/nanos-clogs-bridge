-- Server/Commands.lua
-- clogs console command family for ClogsBridge.

---🟦 Server
---Creates a command handler bound to an owned settings and output provider.
---@class ClogsCommandRuntime
---@field Handle fun(...: string)
---@param settings_api table Settings operations
---@param dependencies? table Console, sync and session providers
---@return ClogsCommandRuntime runtime Command operations
function ClogsBridge.NewCommandRuntime(settings_api, dependencies)
    dependencies = dependencies or {}
    local console_api = dependencies.console_api or Console
    local sync_setting = dependencies.sync_setting or function(setting, value)
        ClogsBridge.SyncSettingToClients(setting, value)
    end
    local get_session_id = dependencies.get_session_id or function()
        return ClogsBridge.GetSessionId and ClogsBridge.GetSessionId() or "N/A"
    end
    local get_provenance = dependencies.get_provenance or function()
        return ClogsBridge.GetSettingsProvenance()
    end
    local get_rate_limit_window_ms = dependencies.get_rate_limit_window_ms or function()
        return ClogsBridge.RateLimitWindowMs or 1000
    end
    local runtime = {}

    ---🟦 Server
    ---Prints command usage help.
    local function PrintHelp()
        console_api.Log("clogs <start|stop|set <setting> <value>|status>")
    end

    ---🟦 Server
    ---Parses a boolean token.
    ---@param value string
    ---@return boolean|nil parsed
    local function ParseBool(value)
        if value == "true" then return true end
        if value == "false" then return false end
        return nil
    end

    ---🟦 Server
    ---Parses a comma-separated LogTypes value into a list.
    ---@param value string
    ---@return string[]|nil types
    local function ParseLogTypes(value)
        local types = {}
        for token in string.gmatch(value, "[^,]+") do
            local trimmed = string.gsub(token, "%s", "")
            if trimmed ~= "" then table.insert(types, trimmed) end
        end
        if #types == 0 then return nil end
        return types
    end

    ---🟦 Server
    ---Parses and applies one setting update.
    ---@param setting string|nil
    ---@param value string|nil
    local function HandleSet(setting, value)
        if not setting or not value then
            console_api.Warn("usage: clogs set <setting> <value>")
            return
        end
        ---@type any
        local parsed_value = value
        if setting == "Enabled" or setting == "PrintToConsole" or setting == "StoreToFile"
            or setting == "BufferEnabled" or setting == "StackIdentical"
            or setting == "RateLimitEnabled" or setting == "RateLimitReport" then
            parsed_value = ParseBool(value)
            if parsed_value == nil then
                console_api.Warn(string.format("clogs set %s: expected true or false", setting))
                return
            end
        elseif setting == "MaxLogsPerSecond" or setting == "GlobalMaxLogsPerSecond"
            or setting == "FlushIntervalMs" or setting == "BufferMaxEntries" then
            if setting == "GlobalMaxLogsPerSecond" and value == "nil" then
                parsed_value = nil
            else
                parsed_value = tonumber(value)
                if parsed_value == nil then
                    console_api.Warn(string.format("clogs set %s: expected a number", setting))
                    return
                end
            end
        elseif setting == "LogTypes" then
            if value == "nil" then
                parsed_value = nil
            else
                parsed_value = ParseLogTypes(value)
                if parsed_value == nil then
                    console_api.Warn(string.format("clogs set %s: expected a comma-separated list", setting))
                    return
                end
            end
        elseif setting == "MinLogType" and value == "nil" then
            parsed_value = nil
        end

        if settings_api.SetSetting(setting, parsed_value, "console-override") then
            console_api.Log(string.format("clogs: set %s = %s", setting, tostring(parsed_value)))
            if ClogsBridge.IsClientSetting(setting) then
                sync_setting(setting, parsed_value)
            end
        end
    end

    ---🟦 Server
    ---Formats an optional log type list for status output.
    ---@param log_types string[]|nil
    ---@return string text
    local function FormatLogTypes(log_types)
        if type(log_types) == "table" then return table.concat(log_types, ",") end
        return tostring(log_types)
    end

    ---🟦 Server
    ---Prints the current settings snapshot.
    local function HandleStatus()
        local settings = settings_api.GetSettings()
        local session_id = get_session_id()
        local provenance = get_provenance()
        console_api.Log(string.format(
            "Enabled=%s PrintToConsole=%s [server-only] StoreToFile=%s [server-only] BaseDirectory=%s [server-only] MinLogType=%s LogTypes=%s",
            tostring(settings.Enabled), tostring(settings.PrintToConsole),
            tostring(settings.StoreToFile), tostring(settings.BaseDirectory),
            tostring(settings.MinLogType), FormatLogTypes(settings.LogTypes)))
        console_api.Log(string.format(
            "BufferEnabled=%s FlushIntervalMs=%s StackIdentical=%s BufferMaxEntries=%s",
            tostring(settings.BufferEnabled), tostring(settings.FlushIntervalMs),
            tostring(settings.StackIdentical), tostring(settings.BufferMaxEntries)))
        console_api.Log(string.format(
            "RateLimitEnabled=%s [server-only] MaxLogsPerSecond=%s [server-only] GlobalMaxLogsPerSecond=%s [server-only] RateLimitReport=%s [server-only]",
            tostring(settings.RateLimitEnabled), tostring(settings.MaxLogsPerSecond),
            tostring(settings.GlobalMaxLogsPerSecond), tostring(settings.RateLimitReport)))
        console_api.Log(string.format(
            "RateLimitWindowMs=%d [server-only] SettingsGeneration=%d SettingsReason=%s [server-only]",
            get_rate_limit_window_ms(), provenance.Generation, tostring(provenance.Reason)))
        console_api.Log(string.format("Session=%s OutputDir=%s/%s",
            session_id, settings.BaseDirectory, session_id))
        console_api.Log("Client-consumed settings (Enabled, MinLogType, LogTypes, BufferEnabled, FlushIntervalMs, StackIdentical, BufferMaxEntries) sync to clients automatically.")
        console_api.Log("Console overrides apply to the current settings generation only; reapply them after a package reload.")
    end

    ---🟦 Server
    ---Handles the clogs command and dispatches its subcommands.
    ---@param ... string Raw arguments (first argument is the subcommand)
    function runtime.Handle(...)
        local args = { ... }
        local subcommand = args[1]
        if subcommand == "start" then
            settings_api.SetEnabled(true, "console-override")
            sync_setting("Enabled", true)
            console_api.Log("clogs: bridge started")
        elseif subcommand == "stop" then
            settings_api.SetEnabled(false, "console-override")
            sync_setting("Enabled", false)
            console_api.Log("clogs: bridge stopped")
        elseif subcommand == "set" then
            HandleSet(args[2], args[3])
        elseif subcommand == "status" then
            HandleStatus()
        else
            PrintHelp()
        end
    end

    return runtime
end

local command_runtime = ClogsBridge.NewCommandRuntime(ClogsBridge)
ClogsBridge.OnClogsCommand = command_runtime.Handle

Console.RegisterCommand("clogs", ClogsBridge.OnClogsCommand,
    "clogs bridge control", { "start", "stop", "set <setting> <value>", "status" })
