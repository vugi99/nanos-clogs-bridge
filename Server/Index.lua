-- Server/Index.lua
-- Server entry point: receives forwarded client logs, applies server-side
-- filtering, prints to console and stores to file.

Package.Require("Server/Commands.lua")
Package.Require("Server/RateLimit.lua")
Package.Require("Server/Storage.lua")
ClogsBridge.InitSession()

---🟦 Server
---Applies persisted overrides from the server's [custom_settings] section.
---A 'clogs' table key may carry any known setting, e.g.:
---   [custom_settings]
---   clogs = { MaxLogsPerSecond = 10000, GlobalMaxLogsPerSecond = 50000 }
---Values are validated through ClogsBridge.SetSettings; rejected keys are
---reported once at startup. Pass an explicit table in tests.
---@param custom_settings? table Server.GetCustomSettings() result (test seam)
---@param settings_api? table Optional owned settings model
---@param warn? fun(message: string) Warning sink for an owned application
function ClogsBridge.ApplyCustomSettings(custom_settings, settings_api, warn)
    local settings = custom_settings
    if not settings and Server and Server.GetCustomSettings then
        settings = Server.GetCustomSettings()
    end
    if not settings or type(settings.clogs) ~= "table" then return end
    local target_settings = settings_api or ClogsBridge
    local result = target_settings.SetSettings(settings.clogs, "custom-settings")
    if not result.success then
        if warn then
            warn("clogs: ignored invalid custom settings for: " .. table.concat(result.rejected, ", "))
        else
            Console.Warn("clogs: ignored invalid custom settings for: " .. table.concat(result.rejected, ", "))
        end
    end
end

ClogsBridge.ApplyCustomSettings()

---🟦 Server
---Replicates a client-consumed setting change to all connected clients.
---@param setting string Setting name (caller filters via IsClientSetting)
---@param value any New value
function ClogsBridge.SyncSettingToClients(setting, value)
    Events.BroadcastRemote("ClogsBridge:SyncSetting", Reliability.Reliable, {
        name = setting, value = value,
    })
end

---🟦 Server
---Replays the current client-consumed settings snapshot to a single player.
---Nil-valued settings are omitted (the client default is nil anyway).
---@param player Player The player that just joined
---@param settings_api? table Optional owned settings model
---@param call_remote? fun(...: any) Optional remote delivery callback
function ClogsBridge.SyncSettingsToPlayer(player, settings_api, call_remote)
    settings_api = settings_api or ClogsBridge
    call_remote = call_remote or function(...)
        Events.CallRemote(...)
    end
    local snapshot = {}
    for name in pairs(settings_api.GetSettings()) do
        if ClogsBridge.IsClientSetting(name) then
            snapshot[name] = settings_api.GetSetting(name)
        end
    end
    call_remote("ClogsBridge:SyncSetting", player, Reliability.Reliable, {
        settings = snapshot,
    })
end

Player.Subscribe("Ready", function(player)
    ClogsBridge.SyncSettingsToPlayer(player)
end)

---🟦 Server
---Timestamp of the last throttled malformed-entry warning (ms).
---@type integer
local last_malformed_warn_ms = 0

---🟦 Server
---Builds the identity block for a player, authoritatively.
---@param player Player
---@return table identity { ID = integer, SteamID = string, Name = string }
function ClogsBridge.GetPlayerIdentity(player)
    return {
        ID = player:GetID(),
        SteamID = player:GetSteamID(),
        Name = player:GetName(),
    }
end

---🟦 Server
---Pure formatter producing a game-style log line.
---@param identity table Player identity
---@param entry ClogsLogEntry Forwarded entry
---@return string line
function ClogsBridge.FormatLogLine(identity, entry)
    local timestamp_ms = entry.ClientTime or Server.GetTime()
    local time_str = os.date("%Y-%m-%d %H:%M:%S", math.floor(timestamp_ms / 1000))
    local type_name = entry.Type or "Display"

    local line = string.format("%s  %s  [%s %d %s] %s",
        time_str, type_name, identity.Name, identity.ID, identity.SteamID, entry.Text)

    if entry.Count and entry.Count > 1 then
        line = string.format("%s (x%d)", line, entry.Count)
    end
    return line
end

---🟦 Server
---Server-side acceptance filter (string-based).
---@param entry ClogsLogEntry|{ Type: string } Forwarded entry
---@return boolean accept
function ClogsBridge.ServerShouldAccept(entry, settings_api)
    settings_api = settings_api or ClogsBridge
    if settings_api.GetSetting("Enabled") == false then return false end

    local log_types = settings_api.GetSetting("LogTypes")
    if log_types then
        return ClogsBridge.LogTypeInSet(entry.Type, log_types)
    end

    local min_type = settings_api.GetSetting("MinLogType")
    if min_type then
        return ClogsBridge.LogTypeSeverity(entry.Type) >= ClogsBridge.LogTypeSeverity(min_type)
    end

    return true
end

---🟦 Server
---Prints a formatted line, routing to Console.Error/Warn/Log by type.
---@param identity table Player identity
---@param entry ClogsLogEntry Forwarded entry
function ClogsBridge.PrintLog(identity, entry)
    local line = ClogsBridge.FormatLogLine(identity, entry)
    local entry_type = entry.Type
    if entry_type == "Error" or entry_type == "ScriptingError" or entry_type == "Fatal" then
        Console.Error(line)
    elseif entry_type == "Warning" or entry_type == "ScriptingWarn" then
        Console.Warn(line)
    else
        Console.Log(line)
    end
end

---🟦 Server
---Handles a log entry submitted by a client.
---Internal entry point: the network boundary is ClogsBridge.NewRemoteLogHandler,
---which keeps fixture-owned dependencies out of client-reachable arguments.
---@param player Player The sending player
---@param entry any Forwarded entry
---@param dependencies? table Optional owned processing dependencies for fixtures
function ClogsBridge.HandleRemoteLog(player, entry, dependencies)
    dependencies = dependencies or {}
    local get_setting = dependencies.get_setting or ClogsBridge.GetSetting
    local rate_limit_allow = dependencies.rate_limit_allow or ClogsBridge.RateLimitAllow

    if type(entry) ~= "table"
        or type(entry.Text) ~= "string"
        or type(entry.Type) ~= "string"
        or (entry.ClientTime ~= nil and type(entry.ClientTime) ~= "number")
        or (entry.Count ~= nil and type(entry.Count) ~= "number") then
        local now = dependencies.get_time and dependencies.get_time() or Server.GetTime()
        if dependencies.on_malformed then
            dependencies.on_malformed(now)
        elseif now - last_malformed_warn_ms >= 1000 then
            last_malformed_warn_ms = now
            Console.Warn("clogs: dropped a malformed log entry.")
        end
        return
    end

    -- Rate limit first (right after payload validation): dropped logs skip
    -- identity derivation, filtering, printing and storage entirely.
    if not rate_limit_allow(player) then return end

    local identity = ClogsBridge.GetPlayerIdentity(player)

    if dependencies.should_accept then
        if not dependencies.should_accept(entry) then return end
    elseif not ClogsBridge.ServerShouldAccept(entry) then
        return
    end

    if get_setting("PrintToConsole") == true then
        if dependencies.print_log then
            dependencies.print_log(identity, entry)
        else
            ClogsBridge.PrintLog(identity, entry)
        end
    end
    if get_setting("StoreToFile") == true then
        if dependencies.store_log then
            dependencies.store_log(identity, entry)
        else
            ClogsBridge.StoreLog(identity, entry)
        end
    end
end

---🟦 Server
---Builds the network entry point for `ClogsBridge:SubmitLog`.
---The engine forwards every remaining client argument to a subscribed callback,
---so this boundary accepts exactly (player, entry) and binds server-owned
---processing dependencies. Client-supplied arguments can never replace them.
---@param dependencies? table Server-owned processing dependencies
---@return fun(player: Player, entry: any) handler
function ClogsBridge.NewRemoteLogHandler(dependencies)
    return function(player, entry)
        ClogsBridge.HandleRemoteLog(player, entry, dependencies)
    end
end

Events.SubscribeRemote("ClogsBridge:SubmitLog", ClogsBridge.NewRemoteLogHandler())

Package.Subscribe("Unload", function()
    ClogsBridge.ShutdownStorage()
end)
