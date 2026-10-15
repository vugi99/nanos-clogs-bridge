-- Shared/Tests/FixtureTests.lua
-- Regressions for exact fixture restoration on assertion and skip exits.

local Fixtures = Package.Require("clogs-bridge/Shared/TestSupport/LoggingFixtures.lua")
local settings_runtime = ClogsBridge.NewSettingsRuntime({})

Collider.describe("ClogsBridge logging fixtures", function()
    Collider.it("restores exact settings and optional keys after an assertion", function()
        settings_runtime.SetSetting("Enabled", false)
        settings_runtime.SetSetting("LogTypes", { "Warning", "Error" })
        local before = Fixtures.CaptureSettings(settings_runtime)

        local ok = pcall(function()
            Fixtures.WithLoggingSettings(settings_runtime, function()
                settings_runtime.SetSetting("Enabled", true)
                settings_runtime.SetSetting("MinLogType", "Error")
                Collider.expect(false).to.equal(true)
            end)
        end)

        Collider.expect(ok).to.equal(false)
        local restored = Fixtures.CaptureSettings(settings_runtime)
        Collider.expect(restored.Enabled).to.equal(before.Enabled)
        Collider.expect(restored.MinLogType).to.equal(before.MinLogType)
        Collider.expect(restored.LogTypes).to.equaltable(before.LogTypes)
        restored.LogTypes[1] = "mutated snapshot"
        Collider.expect(settings_runtime.GetSetting("LogTypes")[1]).to.equal("Warning")
    end)

    Collider.it("preserves the skip sentinel and restores settings", function()
        settings_runtime.SetSetting("Enabled", false)
        local before = Fixtures.CaptureSettings(settings_runtime)

        local ok, result = pcall(function()
            Fixtures.WithLoggingSettings(settings_runtime, function()
                settings_runtime.SetSetting("Enabled", true)
                Collider.skip("fixture cleanup regression")
            end)
        end)

        Collider.expect(ok).to.equal(false)
        Collider.expect(type(result)).to.equal("table")
        local skip = assert(result)
        Collider.expect(skip.__collider_skip).to.equal(true)
        Collider.expect(settings_runtime.GetSetting("Enabled")).to.equal(before.Enabled)
        Collider.expect(settings_runtime.GetSetting("MinLogType")).to.equal(before.MinLogType)
    end)
end)
