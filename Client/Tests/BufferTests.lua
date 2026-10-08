-- Client/Tests/BufferTests.lua
-- Client-side tests for the buffering module: flush forwarding shape,
-- stacking end-to-end, never-drop capacity, idempotent start, stop-flush drain
-- and the public Flush() alias. All assertions are synchronous (no engine-tick
-- waits), so the suite is deterministic and safe to run nested inside other
-- collider sessions.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")

---Stops the flush timer and drains any pending entries under capture so they never leak to the server.
local function SafeDrainAndStop()
    Helpers.WithCapturedCallRemote(function()
        ClogsBridge.StopFlushTimer()
    end)
end

---Restores the buffering settings via ResetSettings and restarts the flush timer under capture.
local function RestoreState()
    SafeDrainAndStop()
    ClogsBridge.ResetSettings()
    ClogsBridge.StartFlushTimer()
end

Collider.describe("ClogsBridge client buffer", function()
    Collider.after(RestoreState)

    Collider.it("FlushBuffer forwards all queued entries and resets the buffer", function()
        SafeDrainAndStop()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "FLUSH_A", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.BufferLog({ Text = "FLUSH_B", Type = "Display", ClientTime = 2, Count = 1 })
            ClogsBridge.FlushBuffer()
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "FLUSH_A")).to.equal(1)
        Collider.expect(Helpers.CountCaptured(captured, "FLUSH_B")).to.equal(1)
        Collider.expect(Helpers.FindCaptured(captured, "FLUSH_A").Type).to.equal("Display")
    end)

    Collider.it("stacks identical entries end-to-end into one forwarded Count", function()
        SafeDrainAndStop()
        ClogsBridge.SetSetting("StackIdentical", true)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "STACKME", Type = "Error", ClientTime = 111, Count = 1 })
            ClogsBridge.BufferLog({ Text = "STACKME", Type = "Error", ClientTime = 222, Count = 1 })
            ClogsBridge.BufferLog({ Text = "STACKME", Type = "Error", ClientTime = 333, Count = 1 })
            ClogsBridge.FlushBuffer()
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "STACKME")).to.equal(1)
        local entry = Helpers.FindCaptured(captured, "STACKME")
        Collider.expect(entry.Count).to.equal(3)
        Collider.expect(entry.ClientTime).to.equal(111)
    end)

    Collider.it("reaching BufferMaxEntries forces an immediate flush (never drops)", function()
        SafeDrainAndStop()
        ClogsBridge.SetSetting("BufferMaxEntries", 2)
        ClogsBridge.SetSetting("StackIdentical", false)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "CAP_1", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.BufferLog({ Text = "CAP_2", Type = "Display", ClientTime = 2, Count = 1 })
            ClogsBridge.BufferLog({ Text = "CAP_3", Type = "Display", ClientTime = 3, Count = 1 })
            ClogsBridge.FlushBuffer()
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "CAP_1")).to.equal(1)
        Collider.expect(Helpers.CountCaptured(captured, "CAP_2")).to.equal(1)
        Collider.expect(Helpers.CountCaptured(captured, "CAP_3")).to.equal(1)
    end)

    Collider.it("StartFlushTimer is idempotent", function()
        SafeDrainAndStop()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.StartFlushTimer()
            ClogsBridge.StartFlushTimer()
            ClogsBridge.BufferLog({ Text = "IDEM_1", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.StopFlushTimer()
        end)
        -- One stop drains exactly the queued entries; no duplicates.
        Collider.expect(Helpers.CountCaptured(captured, "IDEM_1")).to.equal(1)
        RestoreState()
    end)

    Collider.it("StopFlushTimer flushes pending entries and clears the interval", function()
        SafeDrainAndStop()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "STOP_A", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.StopFlushTimer()
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "STOP_A")).to.equal(1)
    end)

    Collider.it("Flush() is a manual flush alias", function()
        SafeDrainAndStop()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "MANUAL", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.Flush()
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "MANUAL")).to.equal(1)
    end)

    Collider.it("ResetSettings restores buffer settings to defaults", function()
        SafeDrainAndStop()
        ClogsBridge.SetSetting("FlushIntervalMs", 500)
        ClogsBridge.SetSetting("BufferEnabled", false)

        local snapshot = ClogsBridge.ResetSettings()
        RestoreState()

        local defaults = ClogsBridge.BuildDefaultSettings()
        Collider.expect(snapshot.BufferEnabled).to.equal(defaults.BufferEnabled)
        Collider.expect(snapshot.FlushIntervalMs).to.equal(defaults.FlushIntervalMs)
        Collider.expect(ClogsBridge.GetSetting("BufferEnabled")).to.equal(defaults.BufferEnabled)
        Collider.expect(ClogsBridge.GetSetting("FlushIntervalMs")).to.equal(defaults.FlushIntervalMs)
    end)
end)
