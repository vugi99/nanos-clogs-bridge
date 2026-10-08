-- Client/Tests/SettingsSyncTests.lua
-- Client-side tests for the server-to-client settings sync handler:
-- single-setting payloads, snapshot payloads, malformed payloads and
-- server-only name filtering. All assertions are synchronous and the mutated
-- settings are restored after each test.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")

---Restores the settings mutated by the sync tests to their defaults.
local function RestoreState()
    ClogsBridge.ResetSettings()
end

Collider.describe("ClogsBridge settings sync", function()
    Collider.after(RestoreState)

    Collider.it("single-setting payload applies the value", function()
        ClogsBridge.HandleSyncSetting({ name = "StackIdentical", value = false })
        Collider.expect(ClogsBridge.GetSetting("StackIdentical")).to.equal(false)
        RestoreState()
        Collider.expect(ClogsBridge.GetSetting("StackIdentical")).to.equal(ClogsBridge.BuildDefaultSettings().StackIdentical)
    end)

    Collider.it("snapshot payload applies all client-consumed keys", function()
        ClogsBridge.HandleSyncSetting({ settings = { BufferEnabled = false, FlushIntervalMs = 1000 } })
        Collider.expect(ClogsBridge.GetSetting("BufferEnabled")).to.equal(false)
        Collider.expect(ClogsBridge.GetSetting("FlushIntervalMs")).to.equal(1000)
        RestoreState()
        Collider.expect(ClogsBridge.GetSetting("BufferEnabled")).to.equal(ClogsBridge.BuildDefaultSettings().BufferEnabled)
        Collider.expect(ClogsBridge.GetSetting("FlushIntervalMs")).to.equal(ClogsBridge.BuildDefaultSettings().FlushIntervalMs)
    end)

    Collider.it("malformed payloads are ignored without crashing", function()
        local before = ClogsBridge.GetSettings()
        ClogsBridge.HandleSyncSetting("garbage")
        ClogsBridge.HandleSyncSetting({ name = 42 })
        ClogsBridge.HandleSyncSetting({})
        local after = ClogsBridge.GetSettings()
        Collider.expect(after.StackIdentical).to.equal(before.StackIdentical)
        Collider.expect(after.BufferEnabled).to.equal(before.BufferEnabled)
        Collider.expect(after.FlushIntervalMs).to.equal(before.FlushIntervalMs)
    end)

    Collider.it("unknown setting name via sync does not crash", function()
        -- The validation warning is captured so its LogEntry never fires into
        -- the live session file after the test.
        Helpers.WithCapturedWarns(function()
            ClogsBridge.HandleSyncSetting({ name = "Bogus", value = true })
            ClogsBridge.HandleSyncSetting({ settings = { Bogus = 1 } })
        end)
    end)

    Collider.it("server-only names in a snapshot are not applied", function()
        local pre_rate_limit = ClogsBridge.GetSetting("RateLimitEnabled")
        local pre_max_logs = ClogsBridge.GetSetting("MaxLogsPerSecond")
        ClogsBridge.HandleSyncSetting({ settings = { RateLimitEnabled = false, MaxLogsPerSecond = 5 } })
        Collider.expect(ClogsBridge.GetSetting("RateLimitEnabled")).to.equal(pre_rate_limit)
        Collider.expect(ClogsBridge.GetSetting("MaxLogsPerSecond")).to.equal(pre_max_logs)
    end)
end)
