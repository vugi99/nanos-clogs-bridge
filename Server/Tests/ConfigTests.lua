-- Tests/Server/ConfigTests.lua
-- Server-side collider tests for the ClogsBridge settings model.

local Fixtures = Package.Require("clogs-bridge/Shared/TestSupport/LoggingFixtures.lua")
local warnings = {}
local settings_runtime = ClogsBridge.NewSettingsRuntime({
    warn = function(message) table.insert(warnings, tostring(message)) end,
})

Collider.describe("ClogsBridge Config", function()
    Fixtures.RegisterLoggingSettingsHooks(settings_runtime)

    Collider.it("returns default settings", function()
        local s = settings_runtime.GetSettings()
        local defaults = ClogsBridge.BuildDefaultSettings()
        for k, v in pairs(defaults) do
            Collider.expect(s[k]).to.equal(v)
        end
        Collider.expect(s.MinLogType).to.equal(nil)
        Collider.expect(s.LogTypes).to.equal(nil)
        Collider.expect(s.GlobalMaxLogsPerSecond).to.equal(nil)
    end)

    Collider.it("set/get and boolean false handling", function()
        Collider.expect(settings_runtime.SetSetting("Enabled", false)).to.equal(true)
        Collider.expect(settings_runtime.IsEnabled()).to.equal(false)
        Collider.expect(settings_runtime.GetSetting("Enabled")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("Enabled", true)).to.equal(true)
    end)

    Collider.it("rejects unknown and mistyped settings", function()
        Collider.expect(settings_runtime.SetSetting("UnknownSetting", 1)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("Enabled", "yes")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("BaseDirectory", 42)).to.equal(false)
        Collider.expect(settings_runtime.IsEnabled()).to.equal(true)
    end)

    Collider.it("validates MinLogType and LogTypes values", function()
        Collider.expect(settings_runtime.SetSetting("MinLogType", 5)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("LogTypes", "Error,Warning")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("LogTypes", { "Error", 5 })).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("LogTypes", { "Error", "Warning" })).to.equal(true)
        settings_runtime.SetSetting("LogTypes", nil)
    end)

    Collider.it("validates buffering settings types", function()
        Collider.expect(settings_runtime.SetSetting("BufferEnabled", "yes")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("StackIdentical", 1)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("FlushIntervalMs", -1)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("FlushIntervalMs", 0)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("FlushIntervalMs", 1.5)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("FlushIntervalMs", "250")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("BufferMaxEntries", 0)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("BufferMaxEntries", 256)).to.equal(true)
        Collider.expect(settings_runtime.SetSetting("FlushIntervalMs", 250)).to.equal(true)
        Collider.expect(settings_runtime.GetSetting("BufferMaxEntries")).to.equal(256)
    end)

    Collider.it("validates rate-limit settings types", function()
        Collider.expect(settings_runtime.SetSetting("RateLimitEnabled", "yes")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("MaxLogsPerSecond", -1)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("MaxLogsPerSecond", 0)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("MaxLogsPerSecond", 1.5)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("MaxLogsPerSecond", "50")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("MaxLogsPerSecond", 50)).to.equal(true)
        Collider.expect(settings_runtime.SetSetting("GlobalMaxLogsPerSecond", 0)).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("GlobalMaxLogsPerSecond", "100")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("GlobalMaxLogsPerSecond", 100)).to.equal(true)
        Collider.expect(settings_runtime.SetSetting("GlobalMaxLogsPerSecond", nil)).to.equal(true)
        Collider.expect(settings_runtime.SetSetting("RateLimitReport", "yes")).to.equal(false)
        Collider.expect(settings_runtime.SetSetting("RateLimitReport", true)).to.equal(true)
        Collider.expect(settings_runtime.GetSetting("MaxLogsPerSecond")).to.equal(50)
        Collider.expect(settings_runtime.GetSetting("GlobalMaxLogsPerSecond")).to.equal(nil)
    end)

    Collider.it("bulk setter reports rejected keys", function()
        local result = settings_runtime.SetSettings({ Enabled = true, Bogus = 1 })
        Collider.expect(result.success).to.equal(false)
        Collider.expect(result.rejected).to.have("Bogus")
        Collider.expect(settings_runtime.IsEnabled()).to.equal(true)
    end)

    Collider.it("bulk setter rejects non-table input", function()
        local result = settings_runtime.SetSettings(nil)
        Collider.expect(result.success).to.equal(false)
    end)

    Collider.it("applies persisted custom settings from the clogs table", function()
        ClogsBridge.ApplyCustomSettings({
            clogs = { MaxLogsPerSecond = 10000, GlobalMaxLogsPerSecond = 50000, RateLimitReport = true },
        }, settings_runtime, function(message) table.insert(warnings, tostring(message)) end)
        Collider.expect(settings_runtime.GetSetting("MaxLogsPerSecond")).to.equal(10000)
        Collider.expect(settings_runtime.GetSetting("GlobalMaxLogsPerSecond")).to.equal(50000)
        Collider.expect(settings_runtime.GetSetting("RateLimitReport")).to.equal(true)
    end)

    Collider.it("ignores a missing or invalid clogs custom settings table", function()
        settings_runtime.SetSetting("MaxLogsPerSecond", 50)
        local result = ClogsBridge.ApplyCustomSettings({}, settings_runtime)
        Collider.expect(result).to.equal(nil)
        ClogsBridge.ApplyCustomSettings({
            clogs = { MaxLogsPerSecond = -1, Bogus = 1 },
        }, settings_runtime, function(message) table.insert(warnings, tostring(message)) end)
        Collider.expect(settings_runtime.GetSetting("MaxLogsPerSecond")).to.equal(50)
    end)

    Collider.it("ResetSettings restores default values and returns a fresh snapshot", function()
        settings_runtime.SetSetting("Enabled", false)
        settings_runtime.SetSetting("MaxLogsPerSecond", 50)
        settings_runtime.SetSetting("GlobalMaxLogsPerSecond", 100)
        settings_runtime.SetSetting("MinLogType", "Error")
        settings_runtime.SetSetting("LogTypes", { "Warning", "Error" })
        settings_runtime.SetSetting("RateLimitReport", true)

        local snapshot = settings_runtime.ResetSettings()
        local defaults = ClogsBridge.BuildDefaultSettings()

        for k, v in pairs(defaults) do
            Collider.expect(snapshot[k]).to.equal(v)
            Collider.expect(settings_runtime.GetSetting(k)).to.equal(v)
        end
        Collider.expect(snapshot.GlobalMaxLogsPerSecond).to.equal(nil)
        Collider.expect(snapshot.MinLogType).to.equal(nil)
        Collider.expect(snapshot.LogTypes).to.equal(nil)
        Collider.expect(settings_runtime.GetSetting("GlobalMaxLogsPerSecond")).to.equal(nil)
        Collider.expect(settings_runtime.GetSetting("MinLogType")).to.equal(nil)
        Collider.expect(settings_runtime.GetSetting("LogTypes")).to.equal(nil)

        snapshot.Enabled = false
        Collider.expect(settings_runtime.GetSetting("Enabled")).to.equal(true)
    end)
end)
