-- Tests/Server/CommandTests.lua
-- Server-side collider tests for the clogs console command family.
-- Tests that issue commands for client-consumed settings wrap the calls in
-- CaptureBroadcast so live broadcasts never leak into connected clients
-- (which would otherwise pollute the client-side suites running after this
-- file in the same collider session).

---Runs fn with Events.BroadcastRemote captured; restores it in all paths.
---@param fn fun(captured: table[]) Callback receiving the captured calls
---@return table[] captured List of { ... } vararg captures
local function CaptureBroadcast(fn)
    local captured = {}
    local original = Events.BroadcastRemote
    Events.BroadcastRemote = function(...)
        table.insert(captured, { n = select("#", ...), ... })
    end
    local ok, err = pcall(fn, captured)
    Events.BroadcastRemote = original
    if not ok then error(err, 2) end
    return captured
end

---Runs fn with Events.CallRemote captured; restores it in all paths.
---@param fn fun(captured: table[]) Callback receiving the captured calls
---@return table[] captured List of { ... } vararg captures
local function CaptureCallRemote(fn)
    local captured = {}
    local original = Events.CallRemote
    Events.CallRemote = function(...)
        table.insert(captured, { n = select("#", ...), ... })
    end
    local ok, err = pcall(fn, captured)
    Events.CallRemote = original
    if not ok then error(err, 2) end
    return captured
end

---Runs fn with Console.Log captured; restores it in all paths.
---@param fn fun()
---@return string[] lines Captured log messages
local function CaptureLogs(fn)
    local lines = {}
    local saved_log = Console.Log
    Console.Log = function(msg) table.insert(lines, tostring(msg)) end
    local ok, err = pcall(fn)
    Console.Log = saved_log
    if not ok then error(err, 2) end
    return lines
end

---Returns the first captured SyncSetting broadcast payload for a setting name.
---@param captured table[] Captured Events.BroadcastRemote calls
---@param name string Setting name
---@return table|nil payload { name = string, value = any }
local function FindSyncSetting(captured, name)
    for _, call in ipairs(captured) do
        if call[1] == "ClogsBridge:SyncSetting" and type(call[3]) == "table"
            and call[3].name == name then
            return call[3]
        end
    end
    return nil
end

---Returns the first captured SyncSetting snapshot payload sent to a single player.
---@param captured table[] Captured Events.CallRemote calls
---@return table|nil settings Snapshot table { name = value, ... }
local function FindSyncSnapshot(captured)
    for _, call in ipairs(captured) do
        if call[1] == "ClogsBridge:SyncSetting" and type(call[4]) == "table"
            and type(call[4].settings) == "table" then
            return call[4].settings
        end
    end
    return nil
end

Collider.describe("ClogsBridge commands", function()
    Collider.it("start and stop toggle Enabled", function()
        local captured = CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("stop")
        end)
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(false)
        CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("start")
        end)
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(true)
        Collider.expect(FindSyncSetting(captured, "Enabled")).to.exist()
    end)

    Collider.it("set parses booleans", function()
        local captured = CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "Enabled", "false")
        end)
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(false)
        CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "Enabled", "true")
        end)
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(true)
        Collider.expect(FindSyncSetting(captured, "Enabled")).to.exist()
    end)

    Collider.it("set applies string settings", function()
        ClogsBridge.OnClogsCommand("set", "BaseDirectory", "logs")
        Collider.expect(ClogsBridge.GetSetting("BaseDirectory")).to.equal("logs")
        ClogsBridge.OnClogsCommand("set", "BaseDirectory", "clogs")
    end)

    Collider.it("set parses comma-separated LogTypes", function()
        local captured = CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "LogTypes", "Error,Warning")
        end)
        local log_types = ClogsBridge.GetSetting("LogTypes")
        Collider.expect(#log_types).to.equal(2)
        Collider.expect(log_types[1]).to.equal("Error")
        Collider.expect(log_types[2]).to.equal("Warning")
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" })).to.equal(true)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Chat" })).to.equal(false)
        ClogsBridge.SetSetting("LogTypes", nil)
        Collider.expect(FindSyncSetting(captured, "LogTypes")).to.exist()
    end)

    Collider.it("set parses numeric rate-limit settings", function()
        ClogsBridge.OnClogsCommand("set", "MaxLogsPerSecond", "50")
        Collider.expect(ClogsBridge.GetSetting("MaxLogsPerSecond")).to.equal(50)
        ClogsBridge.OnClogsCommand("set", "GlobalMaxLogsPerSecond", "250")
        Collider.expect(ClogsBridge.GetSetting("GlobalMaxLogsPerSecond")).to.equal(250)
        ClogsBridge.OnClogsCommand("set", "GlobalMaxLogsPerSecond", "nil")
        Collider.expect(ClogsBridge.GetSetting("GlobalMaxLogsPerSecond")).to.equal(nil)
        ClogsBridge.OnClogsCommand("set", "MaxLogsPerSecond", "abc")
        Collider.expect(ClogsBridge.GetSetting("MaxLogsPerSecond")).to.equal(50)
        ClogsBridge.OnClogsCommand("set", "RateLimitEnabled", "false")
        Collider.expect(ClogsBridge.GetSetting("RateLimitEnabled")).to.equal(false)
        ClogsBridge.OnClogsCommand("set", "RateLimitEnabled", "true")
        ClogsBridge.OnClogsCommand("set", "MaxLogsPerSecond", "200")
    end)

    Collider.it("set rejects empty LogTypes without crashing", function()
        ClogsBridge.OnClogsCommand("set", "LogTypes", "")
    end)

    Collider.it("set MinLogType nil resets to nil", function()
        CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "MinLogType", "Error")
            ClogsBridge.OnClogsCommand("set", "MinLogType", "nil")
        end)
        Collider.expect(ClogsBridge.GetSetting("MinLogType")).to.equal(nil)
    end)

    Collider.it("set LogTypes nil resets to nil", function()
        CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "LogTypes", "Error,Warning")
            ClogsBridge.OnClogsCommand("set", "LogTypes", "nil")
        end)
        Collider.expect(ClogsBridge.GetSetting("LogTypes")).to.equal(nil)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" })).to.equal(true)
    end)

    Collider.it("set rejects unknown setting without crashing", function()
        ClogsBridge.OnClogsCommand("set", "Bogus", "x")
    end)

    Collider.it("set rejects invalid boolean value without crashing", function()
        ClogsBridge.OnClogsCommand("set", "Enabled", "maybe")
    end)

    Collider.it("set without value prints usage without crashing", function()
        ClogsBridge.OnClogsCommand("set", "Enabled")
    end)

    Collider.it("set parses the RateLimitReport boolean and rejects non-booleans", function()
        ClogsBridge.OnClogsCommand("set", "RateLimitReport", "true")
        Collider.expect(ClogsBridge.GetSetting("RateLimitReport")).to.equal(true)
        ClogsBridge.OnClogsCommand("set", "RateLimitReport", "banana")
        Collider.expect(ClogsBridge.GetSetting("RateLimitReport")).to.equal(true)
        ClogsBridge.OnClogsCommand("set", "RateLimitReport", "false")
        Collider.expect(ClogsBridge.GetSetting("RateLimitReport")).to.equal(false)
    end)

    Collider.it("status reports RateLimitReport as a server-only setting", function()
        local lines = CaptureLogs(function()
            ClogsBridge.OnClogsCommand("status")
        end)
        local found = false
        for _, line in ipairs(lines) do
            if string.match(line, "RateLimitReport=false %[server%-only%]") then
                found = true
            end
        end
        Collider.expect(found).to.equal(true)
    end)

    Collider.it("set does not broadcast the server-only RateLimitReport setting", function()
        local captured = CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "RateLimitReport", "true")
            ClogsBridge.OnClogsCommand("set", "RateLimitReport", "false")
        end)
        Collider.expect(FindSyncSetting(captured, "RateLimitReport")).to_not.exist()
    end)

    Collider.it("status prints settings without crashing", function()
        ClogsBridge.OnClogsCommand("status")
    end)

    Collider.it("no-arg command prints help without crashing", function()
        ClogsBridge.OnClogsCommand()
    end)

    Collider.it("unknown subcommand prints help without crashing", function()
        ClogsBridge.OnClogsCommand("frobnicate")
    end)

    Collider.it("set broadcasts a client-consumed setting", function()
        local captured = CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "StackIdentical", "false")
            ClogsBridge.OnClogsCommand("set", "StackIdentical", "true")
        end)
        local payload = FindSyncSetting(captured, "StackIdentical")
        Collider.expect(payload).to.exist()
        Collider.expect(payload.value).to.equal(false)
    end)

    Collider.it("set does not broadcast server-only settings", function()
        local captured = CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "RateLimitEnabled", "false")
            ClogsBridge.OnClogsCommand("set", "RateLimitEnabled", "true")
        end)
        Collider.expect(FindSyncSetting(captured, "RateLimitEnabled")).to_not.exist()
    end)

    Collider.it("set with an invalid value does not broadcast", function()
        local captured = CaptureBroadcast(function()
            ClogsBridge.OnClogsCommand("set", "Enabled", "maybe")
        end)
        Collider.expect(FindSyncSetting(captured, "Enabled")).to_not.exist()
    end)

    Collider.it("SyncSettingsToPlayer replays the client-consumed snapshot", function()
        local player = { GetID = function() return 1 end }
        local captured = CaptureCallRemote(function()
            ClogsBridge.SyncSettingsToPlayer(player)
        end)
        local snapshot = FindSyncSnapshot(captured)
        Collider.expect(snapshot).to.exist()
        Collider.expect(snapshot.Enabled).to.equal(true)
        Collider.expect(snapshot.StackIdentical).to.equal(true)
        Collider.expect(snapshot.BufferEnabled).to.equal(true)
        Collider.expect(snapshot.RateLimitEnabled).to.equal(nil)
        Collider.expect(snapshot.PrintToConsole).to.equal(nil)
    end)
end)
