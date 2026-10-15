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

Collider.describe("ClogsBridge live fixture pre-state", function()
    Collider.it("preserves a seeded disabled live state on every fixture exit", function()
        local live_before = Fixtures.CaptureSettings(ClogsBridge)
        local seeded = ClogsBridge.BuildDefaultSettings()
        seeded.Enabled = false
        seeded.PrintToConsole = false
        seeded.StoreToFile = false
        seeded.MinLogType = "Error"
        seeded.LogTypes = { "Warning" }
        Fixtures.ApplySettings(ClogsBridge, seeded)

        local failures = {}

        local normal_ok, normal_error = pcall(function()
            Fixtures.WithLoggingSettings(ClogsBridge, function()
                Collider.expect(ClogsBridge.GetSetting("Enabled")).to.equal(true)
            end)
        end)
        if not normal_ok then
            table.insert(failures, "normal exit raised: " .. tostring(normal_error))
        end

        local failure_ok = pcall(function()
            Fixtures.WithLoggingSettings(ClogsBridge, function()
                Collider.expect(false).to.equal(true)
            end)
        end)
        if failure_ok then table.insert(failures, "assertion failure exit did not raise") end

        local skip_ok, skip_result = pcall(function()
            Fixtures.WithLoggingSettings(ClogsBridge, function()
                Collider.skip("nondefault pre-state regression")
            end)
        end)
        if skip_ok or type(skip_result) ~= "table" or skip_result.__collider_skip ~= true then
            table.insert(failures, "skip exit did not keep the skip sentinel")
        end

        local log_types = ClogsBridge.GetSetting("LogTypes")
        local preserved = ClogsBridge.GetSetting("Enabled") == false
            and ClogsBridge.GetSetting("PrintToConsole") == false
            and ClogsBridge.GetSetting("StoreToFile") == false
            and ClogsBridge.GetSetting("MinLogType") == "Error"
            and type(log_types) == "table" and #log_types == 1 and log_types[1] == "Warning"
        if not preserved then table.insert(failures, "seeded live state was not preserved") end

        local restore_ok, restore_error = pcall(Fixtures.RestoreSettings, ClogsBridge, live_before)
        if not restore_ok then error(restore_error, 0) end
        if #failures > 0 then error(table.concat(failures, "; "), 0) end
    end)
end)
