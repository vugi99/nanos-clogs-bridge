-- Client/Tests/SettingsSyncTests.lua
-- Sync payloads use an owned settings model, leaving live config and timers intact.

local Fixtures = Package.Require("clogs-bridge/Shared/TestSupport/LoggingFixtures.lua")
local warnings = {}
local settings_runtime = ClogsBridge.NewSettingsRuntime({
    warn = function(message)
        table.insert(warnings, tostring(message))
    end,
})

Collider.describe("ClogsBridge settings sync", function()
    Fixtures.RegisterLoggingSettingsHooks(settings_runtime)
    Collider.before(function()
        warnings = {}
    end)

    Collider.it("single-setting payload applies the value to its owned model", function()
        local live_value = ClogsBridge.GetSetting("StackIdentical")
        ClogsBridge.HandleSyncSetting({ name = "StackIdentical", value = false }, settings_runtime)
        Collider.expect(settings_runtime.GetSetting("StackIdentical")).to.equal(false)
        Collider.expect(ClogsBridge.GetSetting("StackIdentical"))
            .to.equal(live_value)
    end)

    Collider.it("snapshot payload applies all client-consumed keys", function()
        local live_buffer_enabled = ClogsBridge.GetSetting("BufferEnabled")
        ClogsBridge.HandleSyncSetting({
            settings = { BufferEnabled = false, FlushIntervalMs = 1000 },
        }, settings_runtime)
        Collider.expect(settings_runtime.GetSetting("BufferEnabled")).to.equal(false)
        Collider.expect(settings_runtime.GetSetting("FlushIntervalMs")).to.equal(1000)
        Collider.expect(ClogsBridge.GetSetting("BufferEnabled")).to.equal(live_buffer_enabled)
    end)

    Collider.it("malformed payloads are ignored without crashing", function()
        local before = settings_runtime.GetSettings()
        ClogsBridge.HandleSyncSetting("garbage", settings_runtime)
        ClogsBridge.HandleSyncSetting({ name = 42 }, settings_runtime)
        ClogsBridge.HandleSyncSetting({}, settings_runtime)
        local after = settings_runtime.GetSettings()
        Collider.expect(after.StackIdentical).to.equal(before.StackIdentical)
        Collider.expect(after.BufferEnabled).to.equal(before.BufferEnabled)
        Collider.expect(after.FlushIntervalMs).to.equal(before.FlushIntervalMs)
    end)

    Collider.it("unknown setting names are rejected without changing live settings", function()
        local live_settings = Fixtures.CaptureSettings(ClogsBridge)
        ClogsBridge.HandleSyncSetting({ name = "Bogus", value = true }, settings_runtime)
        ClogsBridge.HandleSyncSetting({ settings = { Bogus = 1 } }, settings_runtime)
        Collider.expect(#warnings > 0).to.equal(true)
        Collider.expect(ClogsBridge.GetSetting("Enabled")).to.equal(live_settings.Enabled)
    end)

    Collider.it("server-only names in a snapshot are not applied", function()
        local pre_rate_limit = settings_runtime.GetSetting("RateLimitEnabled")
        local pre_max_logs = settings_runtime.GetSetting("MaxLogsPerSecond")
        ClogsBridge.HandleSyncSetting({
            settings = { RateLimitEnabled = false, MaxLogsPerSecond = 5 },
        }, settings_runtime)
        Collider.expect(settings_runtime.GetSetting("RateLimitEnabled")).to.equal(pre_rate_limit)
        Collider.expect(settings_runtime.GetSetting("MaxLogsPerSecond")).to.equal(pre_max_logs)
    end)
end)
