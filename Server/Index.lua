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
function ClogsBridge.ApplyCustomSettings(custom_settings)
    local settings = custom_settings
    if not settings and Server and Server.GetCustomSettings then
        settings = Server.GetCustomSettings()
    end
    if not settings or type(settings.clogs) ~= "table" then return end
    local result = ClogsBridge.SetSettings(settings.clogs)
    if not result.success then
        Console.Warn("clogs: ignored invalid custom settings for: " .. table.concat(result.rejected, ", "))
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
function ClogsBridge.SyncSettingsToPlayer(player)
    local snapshot = {}
    for name in pairs(ClogsBridge.GetSettings()) do
        if ClogsBridge.IsClientSetting(name) then
            snapshot[name] = ClogsBridge.GetSetting(name)
        end
    end
    Events.CallRemote("ClogsBridge:SyncSetting", player, Reliability.Reliable, {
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
function ClogsBridge.ServerShouldAccept(entry)
    if ClogsBridge.GetSetting("Enabled") == false then return false end

    local log_types = ClogsBridge.GetSetting("LogTypes")
    if log_types then
        return ClogsBridge.LogTypeInSet(entry.Type, log_types)
    end

    local min_type = ClogsBridge.GetSetting("MinLogType")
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
---@param player Player The sending player
---@param entry any Forwarded entry
function ClogsBridge.HandleRemoteLog(player, entry)
    if type(entry) ~= "table"
        or type(entry.Text) ~= "string"
        or type(entry.Type) ~= "string"
        or (entry.ClientTime ~= nil and type(entry.ClientTime) ~= "number")
        or (entry.Count ~= nil and type(entry.Count) ~= "number") then
        local now = Server.GetTime()
        if now - last_malformed_warn_ms >= 1000 then
            last_malformed_warn_ms = now
            Console.Warn("clogs: dropped a malformed log entry.")
        end
        return
    end

    -- Rate limit first (right after payload validation): dropped logs skip
    -- identity derivation, filtering, printing and storage entirely.
    if not ClogsBridge.RateLimitAllow(player) then return end

    local identity = ClogsBridge.GetPlayerIdentity(player)

    if not ClogsBridge.ServerShouldAccept(entry) then return end

    if ClogsBridge.GetSetting("PrintToConsole") == true then
        ClogsBridge.PrintLog(identity, entry)
    end
    if ClogsBridge.GetSetting("StoreToFile") == true then
        ClogsBridge.StoreLog(identity, entry)
    end
end

Events.SubscribeRemote("ClogsBridge:SubmitLog", ClogsBridge.HandleRemoteLog)

Package.Subscribe("Unload", function()
    ClogsBridge.ShutdownStorage()
end)
