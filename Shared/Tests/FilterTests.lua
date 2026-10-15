-- Shared/Tests/FilterTests.lua
-- Pure LogType severity mapping and ShouldForward filtering tests
-- (run on both server and client).

local Fixtures = Package.Require("clogs-bridge/Shared/TestSupport/LoggingFixtures.lua")

---🟨 Shared
---Builds a filtering input independent of live operator settings.
---@return ClogsBridgeSettings settings
local function FilterInput()
    local settings = ClogsBridge.BuildDefaultSettings()
    settings.Enabled = true
    settings.LogTypes = nil
    settings.MinLogType = nil
    return settings
end

Collider.describe("ClogsBridge LogType filtering", function()
    Collider.it("maps names and severities", function()
        Collider.expect(ClogsBridge.LogTypeName(LogType.Error)).to.equal("Error")
        Collider.expect(ClogsBridge.LogTypeSeverity("Error")).to.equal(9)
        Collider.expect(ClogsBridge.LogTypeSeverity("ScriptingError")).to.equal(9)
        Collider.expect(ClogsBridge.LogTypeSeverity("Warning")).to.equal(8)
        Collider.expect(ClogsBridge.LogTypeSeverity("ScriptingWarn")).to.equal(8)
        Collider.expect(ClogsBridge.LogTypeSeverity("Fatal")).to.equal(10)
        Collider.expect(ClogsBridge.LogTypeSeverity("Verbose")).to.equal(1)
    end)

    Collider.it("ShouldForward respects Enabled", function()
        local s = FilterInput()
        s.Enabled = false
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, nil)).to.equal(false)
    end)

    Collider.it("ShouldForward uses LogTypes set", function()
        local s = FilterInput()
        s.LogTypes = { "Error" }
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, nil)).to.equal(true)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Warning, s, nil)).to.equal(false)
    end)

    Collider.it("ShouldForward threshold with resolved min type", function()
        local s = FilterInput()
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, "Display")).to.equal(true)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, s, "Display")).to.equal(false)
    end)

    Collider.it("ShouldForward uses MinLogType over resolved type", function()
        local s = FilterInput()
        s.MinLogType = "Error"
        Collider.expect(ClogsBridge.ShouldForward(LogType.Warning, s, "Display")).to.equal(false)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Fatal, s, "Display")).to.equal(true)
    end)

    Collider.it("ShouldForward fail-open when no min type", function()
        Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, FilterInput(), nil)).to.equal(true)
    end)

    Collider.it("LogTypeFromLevel maps levels", function()
        Collider.expect(ClogsBridge.LogTypeFromLevel(1)).to.equal("Display")
        Collider.expect(ClogsBridge.LogTypeFromLevel(2)).to.equal("Debug")
        Collider.expect(ClogsBridge.LogTypeFromLevel(3)).to.equal("Verbose")
        Collider.expect(ClogsBridge.LogTypeFromLevel(9)).to.equal(nil)
    end)
end)

Collider.describe("ClogsBridge filtering under a nondefault live pre-state", function()
    Collider.it("pure inputs ignore a seeded disabled live bridge", function()
        local live_before = Fixtures.CaptureSettings(ClogsBridge)
        local seeded = ClogsBridge.BuildDefaultSettings()
        seeded.Enabled = false
        seeded.LogTypes = { "Warning" }
        seeded.MinLogType = "Warning"

        local checks_ok, failure = pcall(function()
            Fixtures.ApplySettings(ClogsBridge, seeded)
            Collider.expect(ClogsBridge.GetSetting("Enabled")).to.equal(false)

            Collider.expect(ClogsBridge.ShouldForward(LogType.Error, FilterInput(), "Display")).to.equal(true)
            Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, FilterInput(), nil)).to.equal(true)

            local by_set = FilterInput()
            by_set.LogTypes = { "Error" }
            Collider.expect(ClogsBridge.ShouldForward(LogType.Error, by_set, nil)).to.equal(true)
            Collider.expect(ClogsBridge.ShouldForward(LogType.Warning, by_set, nil)).to.equal(false)

            local by_min = FilterInput()
            by_min.MinLogType = "Error"
            Collider.expect(ClogsBridge.ShouldForward(LogType.Warning, by_min, "Display")).to.equal(false)
            Collider.expect(ClogsBridge.ShouldForward(LogType.Fatal, by_min, "Display")).to.equal(true)
        end)

        local restore_ok, restore_error = pcall(Fixtures.RestoreSettings, ClogsBridge, live_before)
        if not restore_ok then error(restore_error, 0) end
        if not checks_ok then error(failure, 0) end
    end)
end)
