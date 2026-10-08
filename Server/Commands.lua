-- Server/Commands.lua
-- clogs console command family for ClogsBridge.

---🟦 Server
---Prints command usage help.
local function PrintHelp()
    Console.Log("clogs <start|stop|set <setting> <value>|status>")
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
---@return string[]|nil types Parsed list, or nil when empty
local function ParseLogTypes(value)
    local types = {}
    for token in string.gmatch(value, "[^,]+") do
        local trimmed = string.gsub(token, "%s", "")
        if trimmed ~= "" then
            table.insert(types, trimmed)
        end
    end
    if #types == 0 then return nil end
    return types
end

---🟦 Server
---Handles the set subcommand with single-token values.
---@param setting string|nil
---@param value string|nil
local function HandleSet(setting, value)
    if not setting or not value then
        Console.Warn("usage: clogs set <setting> <value>")
        return
    end
    ---@type any
    local parsed_value = value
    if setting == "Enabled" or setting == "PrintToConsole" or setting == "StoreToFile"
        or setting == "BufferEnabled" or setting == "StackIdentical"
        or setting == "RateLimitEnabled" or setting == "RateLimitReport" then
        parsed_value = ParseBool(value)
        if parsed_value == nil then
            Console.Warn(string.format("clogs set %s: expected true or false", setting))
            return
        end
    elseif setting == "MaxLogsPerSecond" or setting == "GlobalMaxLogsPerSecond"
        or setting == "FlushIntervalMs" or setting == "BufferMaxEntries" then
        if setting == "GlobalMaxLogsPerSecond" and value == "nil" then
            parsed_value = nil
        else
            parsed_value = tonumber(value)
            if parsed_value == nil then
                Console.Warn(string.format("clogs set %s: expected a number", setting))
                return
            end
        end
    elseif setting == "LogTypes" then
        if value == "nil" then
            parsed_value = nil
        else
            parsed_value = ParseLogTypes(value)
            if parsed_value == nil then
                Console.Warn(string.format("clogs set %s: expected a comma-separated list", setting))
                return
            end
        end
    elseif setting == "MinLogType" and value == "nil" then
        parsed_value = nil
    end
    if ClogsBridge.SetSetting(setting, parsed_value) then
        Console.Log(string.format("clogs: set %s = %s", setting, tostring(parsed_value)))
        if ClogsBridge.IsClientSetting(setting) then
            ClogsBridge.SyncSettingToClients(setting, parsed_value)
        end
    end
end

---🟦 Server
---Serializes the LogTypes setting for display.
---@param log_types string[]|nil LogTypes value
---@return string text
local function FormatLogTypes(log_types)
    if type(log_types) == "table" then
        return table.concat(log_types, ",")
    end
    return tostring(log_types)
end

---🟦 Server
---Handles the status subcommand.
local function HandleStatus()
    local s = ClogsBridge.GetSettings()
    Console.Log(string.format("Enabled=%s PrintToConsole=%s [server-only] StoreToFile=%s [server-only] BaseDirectory=%s [server-only] MinLogType=%s LogTypes=%s",
        tostring(s.Enabled), tostring(s.PrintToConsole), tostring(s.StoreToFile),
        tostring(s.BaseDirectory), tostring(s.MinLogType), FormatLogTypes(s.LogTypes)))
    Console.Log(string.format("BufferEnabled=%s FlushIntervalMs=%s StackIdentical=%s BufferMaxEntries=%s",
        tostring(s.BufferEnabled), tostring(s.FlushIntervalMs), tostring(s.StackIdentical),
        tostring(s.BufferMaxEntries)))
    Console.Log(string.format("RateLimitEnabled=%s [server-only] MaxLogsPerSecond=%s [server-only] GlobalMaxLogsPerSecond=%s [server-only] RateLimitReport=%s [server-only]",
        tostring(s.RateLimitEnabled), tostring(s.MaxLogsPerSecond),
        tostring(s.GlobalMaxLogsPerSecond), tostring(s.RateLimitReport)))
    local session_id = ClogsBridge.GetSessionId and ClogsBridge.GetSessionId() or "N/A"
    Console.Log(string.format("Session=%s OutputDir=%s/%s",
        session_id, s.BaseDirectory, session_id))
    Console.Log("Client-consumed settings (Enabled, MinLogType, LogTypes, BufferEnabled, FlushIntervalMs, StackIdentical, BufferMaxEntries) sync to clients automatically.")
end

---🟦 Server
---Handles the clogs command and dispatches subcommands.
---@param ... string Raw arguments (first arg is subcommand)
function ClogsBridge.OnClogsCommand(...)
    local args = { ... }
    local sub = args[1]
    if sub == "start" then
        ClogsBridge.SetEnabled(true)
        ClogsBridge.SyncSettingToClients("Enabled", true)
        Console.Log("clogs: bridge started")
    elseif sub == "stop" then
        ClogsBridge.SetEnabled(false)
        ClogsBridge.SyncSettingToClients("Enabled", false)
        Console.Log("clogs: bridge stopped")
    elseif sub == "set" then
        HandleSet(args[2], args[3])
    elseif sub == "status" then
        HandleStatus()
    else
        PrintHelp()
    end
end

Console.RegisterCommand("clogs", ClogsBridge.OnClogsCommand,
    "clogs bridge control", { "start", "stop", "set <setting> <value>", "status" })
