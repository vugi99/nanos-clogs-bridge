-- Tests/Server/RemoteHandlerTests.lua
-- Server-side collider tests for the remote log handler.

Collider.describe("ClogsBridge remote handler", function()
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
        ClogsBridge.SetSetting("MinLogType", "Error")
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" })).to.equal(true)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Warning" })).to.equal(false)
        ClogsBridge.SetSetting("MinLogType", nil)
    end)

    Collider.it("ServerShouldAccept rejects when disabled", function()
        ClogsBridge.SetSetting("Enabled", false)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" })).to.equal(false)
        ClogsBridge.SetSetting("Enabled", true)
    end)

    Collider.it("drops malformed entries without raising", function()
        ClogsBridge.HandleRemoteLog(MockPlayer(), nil)
        ClogsBridge.HandleRemoteLog(MockPlayer(), { Text = 42, Type = "Error" })
        ClogsBridge.HandleRemoteLog(MockPlayer(), { Text = "ok", Type = 5 })
    end)

    Collider.it("drops entries with invalid ClientTime or Count", function()
        ClogsBridge.HandleRemoteLog(MockPlayer(), { Text = "ok", Type = "Error", ClientTime = "abc" })
        ClogsBridge.HandleRemoteLog(MockPlayer(), { Text = "ok", Type = "Error", ClientTime = 1, Count = "2" })
    end)
end)
