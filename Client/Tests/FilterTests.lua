-- Client/Tests/FilterTests.lua
-- Client-only tests for the live filter resolution: ResolveDefaultMinType maps
-- the real Client.GetLogLevel() value and the default filter forwards only
-- console-visible types. Shared test files cannot hold these (Client.GetLogLevel
-- is client-only).

Collider.describe("ClogsBridge live client filter", function()
    Collider.it("ResolveDefaultMinType matches the live client log level", function()
        local live_level = Client.GetLogLevel()
        local expected = ClogsBridge.LogTypeFromLevel(live_level)
        Collider.expect(ClogsBridge.ResolveDefaultMinType()).to.equal(expected)
    end)

    Collider.it("default filter forwards only console-visible types", function()
        local settings = ClogsBridge.BuildDefaultSettings()
        settings.Enabled = true
        settings.MinLogType = nil
        settings.LogTypes = nil
        local resolved = ClogsBridge.ResolveDefaultMinType()
        assert(resolved)
        -- Error (severity 9) is above any resolvable min -> always forwarded.
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, settings, resolved)).to.equal(true)
        -- Below-min assertion computed from live resolution (robust for any client log level).
        Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, settings, resolved))
            .to.equal(ClogsBridge.LogTypeSeverity("Verbose") >= ClogsBridge.LogTypeSeverity(resolved))
    end)
end)
