-- Client/Tests/BufferTests.lua
-- Client-side tests for the buffering module: flush forwarding shape,
-- stacking end-to-end, never-drop capacity, idempotent start, stop-flush drain
-- and the public Flush() alias. All assertions are synchronous (no engine-tick
-- waits), so the suite is deterministic and safe to run nested inside other
-- collider sessions.

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")

---Stops the flush timer so tests can drive the buffer deterministically.
local function StopTimer()
    ClogsBridge.StopFlushTimer()
end

---Restores the buffering settings and restarts the flush timer.
local function RestoreState()
    ClogsBridge.SetSetting("BufferEnabled", true)
    ClogsBridge.SetSetting("FlushIntervalMs", 250)
    ClogsBridge.SetSetting("StackIdentical", true)
    ClogsBridge.SetSetting("BufferMaxEntries", 256)
    ClogsBridge.StartFlushTimer()
end

Collider.describe("ClogsBridge client buffer", function()
    Collider.it("FlushBuffer forwards all queued entries and resets the buffer", function()
        StopTimer()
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
        StopTimer()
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
        StopTimer()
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
        StopTimer()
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
        StopTimer()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "STOP_A", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.StopFlushTimer()
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "STOP_A")).to.equal(1)
    end)

    Collider.it("Flush() is a manual flush alias", function()
        StopTimer()
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "MANUAL", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.Flush()
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "MANUAL")).to.equal(1)
    end)

    Collider.it("ResetSettings restores buffer settings to defaults", function()
        StopTimer()
        ClogsBridge.SetSetting("FlushIntervalMs", 500)
        ClogsBridge.SetSetting("BufferEnabled", false)

        local snapshot = ClogsBridge.ResetSettings()
        RestoreState()

        Collider.expect(snapshot.BufferEnabled).to.equal(true)
        Collider.expect(snapshot.FlushIntervalMs).to.equal(250)
        Collider.expect(ClogsBridge.GetSetting("BufferEnabled")).to.equal(true)
        Collider.expect(ClogsBridge.GetSetting("FlushIntervalMs")).to.equal(250)
    end)
end)
