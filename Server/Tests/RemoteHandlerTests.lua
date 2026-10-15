-- Tests/Server/RemoteHandlerTests.lua
-- Server-side collider tests for the remote log handler.

local Fixtures = Package.Require("clogs-bridge/Shared/TestSupport/LoggingFixtures.lua")
local settings_runtime = ClogsBridge.NewSettingsRuntime({})
local handler_dependencies = {
    get_setting = settings_runtime.GetSetting,
    rate_limit_allow = function() return true end,
    should_accept = function(entry)
        return ClogsBridge.ServerShouldAccept(entry, settings_runtime)
    end,
    get_time = function() return 1000 end,
    on_malformed = function() end,
}

---🟦 Server
---Invokes a subscribed remote callback with the sender plus every client-supplied
---argument, reproducing the engine's forwarding of extra arguments.
---@param callback function Subscribed network callback
---@param player Player Sending player
---@param ... any Client-supplied arguments
local function InvokeRemote(callback, player, ...)
    callback(player, ...)
end

Collider.describe("ClogsBridge remote handler", function()
    Fixtures.RegisterLoggingSettingsHooks(settings_runtime)

    local function MockPlayer()
        return {
            GetID = function() return 1 end,
            GetSteamID = function() return "76561198000000000" end,
            GetName = function() return "Alex" end,
        }
    end

    Collider.it("formats a log line", function()
        local identity = { ID = 1, SteamID = "76561198000000000", Name = "Alex" }
        local entry = { Text = "Something broke", Type = "Error", ClientTime = 1723545598000, Count = 1 }
        local line = ClogsBridge.FormatLogLine(identity, entry)
        Collider.expect(line).to.match("%[Alex 1 76561198000000000%] Something broke")
        Collider.expect(line).to.match("Error")
        Collider.expect(line).to_not.match("%(x")
    end)

    Collider.it("appends multiplier when Count > 1", function()
        local identity = { ID = 1, SteamID = "s", Name = "n" }
        local entry = { Text = "x", Type = "Display", ClientTime = 1, Count = 5 }
        Collider.expect(ClogsBridge.FormatLogLine(identity, entry)).to.match("%(x5%)")
    end)

    Collider.it("omits multiplier when Count is nil (backward compatible)", function()
        local identity = { ID = 1, SteamID = "s", Name = "n" }
        local entry = { Text = "old", Type = "Display", ClientTime = 1 }
        Collider.expect(ClogsBridge.FormatLogLine(identity, entry)).to_not.match("%(x")
    end)

    Collider.it("omits multiplier when Count is 1", function()
        local identity = { ID = 1, SteamID = "s", Name = "n" }
        local entry = { Text = "old", Type = "Display", ClientTime = 1, Count = 1 }
        Collider.expect(ClogsBridge.FormatLogLine(identity, entry)).to_not.match("%(x")
    end)

    Collider.it("ServerShouldAccept respects settings", function()
        settings_runtime.SetSetting("MinLogType", "Error")
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" }, settings_runtime)).to.equal(true)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Warning" }, settings_runtime)).to.equal(false)
    end)

    Collider.it("ServerShouldAccept rejects when disabled", function()
        settings_runtime.SetSetting("Enabled", false)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" }, settings_runtime)).to.equal(false)
    end)

    Collider.it("drops malformed entries without raising", function()
        ClogsBridge.HandleRemoteLog(MockPlayer(), nil, handler_dependencies)
        ClogsBridge.HandleRemoteLog(MockPlayer(), { Text = 42, Type = "Error" }, handler_dependencies)
        ClogsBridge.HandleRemoteLog(MockPlayer(), { Text = "ok", Type = 5 }, handler_dependencies)
    end)

    Collider.it("drops entries with invalid ClientTime or Count", function()
        ClogsBridge.HandleRemoteLog(MockPlayer(), {
            Text = "ok", Type = "Error", ClientTime = "abc",
        }, handler_dependencies)
        ClogsBridge.HandleRemoteLog(MockPlayer(), {
            Text = "ok", Type = "Error", ClientTime = 1, Count = "2",
        }, handler_dependencies)
    end)

    Collider.it("network entry point ignores extra client arguments", function()
        local calls = { limiter = 0, printed = 0 }
        local handler = ClogsBridge.NewRemoteLogHandler({
            get_setting = function(name) return name == "PrintToConsole" end,
            rate_limit_allow = function()
                calls.limiter = calls.limiter + 1
                return true
            end,
            should_accept = function() return true end,
            print_log = function() calls.printed = calls.printed + 1 end,
            store_log = function() end,
        })
        local player = MockPlayer()
        local entry = { Text = "boundary", Type = "Display", ClientTime = 1, Count = 1 }

        InvokeRemote(handler, player, entry, { rate_limit_allow = true })
        InvokeRemote(handler, player, entry, 42)
        InvokeRemote(handler, player, entry, "rate_limit_allow", false, {})
        InvokeRemote(handler, player, entry)

        Collider.expect(calls.limiter).to.equal(4)
        Collider.expect(calls.printed).to.equal(4)
    end)

    Collider.it("network entry point validates before the limiter", function()
        local calls = { limiter = 0 }
        local handler = ClogsBridge.NewRemoteLogHandler({
            rate_limit_allow = function()
                calls.limiter = calls.limiter + 1
                return true
            end,
            get_time = function() return 1000 end,
            on_malformed = function() end,
        })
        local player = MockPlayer()

        InvokeRemote(handler, player, nil, { rate_limit_allow = true })
        InvokeRemote(handler, player, { Text = 42, Type = "Error" }, { rate_limit_allow = true })
        InvokeRemote(handler, player, { Text = "ok", Type = 5 }, 42)

        Collider.expect(calls.limiter).to.equal(0)
    end)
end)
