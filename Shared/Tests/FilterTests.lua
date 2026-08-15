-- Shared/Tests/FilterTests.lua
-- Pure LogType severity mapping and ShouldForward filtering tests
-- (run on both server and client).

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
        local s = ClogsBridge.GetSettings()
        s.Enabled = false
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, nil)).to.equal(false)
    end)

    Collider.it("ShouldForward uses LogTypes set", function()
        local s = ClogsBridge.GetSettings()
        s.LogTypes = { "Error" }
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, nil)).to.equal(true)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Warning, s, nil)).to.equal(false)
    end)

    Collider.it("ShouldForward threshold with resolved min type", function()
        local s = ClogsBridge.GetSettings()
        s.MinLogType = nil
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, "Display")).to.equal(true)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, s, "Display")).to.equal(false)
    end)

    Collider.it("ShouldForward uses MinLogType over resolved type", function()
        local s = ClogsBridge.GetSettings()
        s.MinLogType = "Error"
        Collider.expect(ClogsBridge.ShouldForward(LogType.Warning, s, "Display")).to.equal(false)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Fatal, s, "Display")).to.equal(true)
    end)

    Collider.it("ShouldForward fail-open when no min type", function()
        local s = ClogsBridge.GetSettings()
        s.MinLogType = nil
        Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, s, nil)).to.equal(true)
    end)

    Collider.it("LogTypeFromLevel maps levels", function()
        Collider.expect(ClogsBridge.LogTypeFromLevel(1)).to.equal("Display")
        Collider.expect(ClogsBridge.LogTypeFromLevel(2)).to.equal("Debug")
        Collider.expect(ClogsBridge.LogTypeFromLevel(3)).to.equal("Verbose")
        Collider.expect(ClogsBridge.LogTypeFromLevel(9)).to.equal(nil)
    end)
end)
