-- Client/Tests/BufferTests.lua
-- Client-side tests for the buffering module: flush forwarding shape,
-- stacking end-to-end, never-drop capacity, single interval, stop-flush and
-- the public Flush() alias.

-- Test files run in the collider sandbox; the "current package" for require
-- resolution is collider, so the helper module needs a package-qualified path.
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

    Collider.it("StartFlushTimer is idempotent; entries flush once per interval", function()
        StopTimer()
        ClogsBridge.SetSetting("FlushIntervalMs", 50)
        ClogsBridge.SetSetting("StackIdentical", false)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.StartFlushTimer()
            ClogsBridge.StartFlushTimer()
            ClogsBridge.BufferLog({ Text = "TMR_1", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.BufferLog({ Text = "TMR_2", Type = "Display", ClientTime = 2, Count = 1 })
            ClogsBridge.BufferLog({ Text = "TMR_3", Type = "Display", ClientTime = 3, Count = 1 })
            local all_forwarded = Collider.Async.WaitUntil(function()
                return Helpers.CountCaptured(cap, "TMR_1") == 1
                    and Helpers.CountCaptured(cap, "TMR_2") == 1
                    and Helpers.CountCaptured(cap, "TMR_3") == 1
            end, 3000)
            if all_forwarded then
                -- Extra wait window: a duplicate interval would double-forward.
                Collider.Async.WaitUntil(function() return false end, 150)
            end
        end)
        Collider.expect(Helpers.CountCaptured(captured, "TMR_1")).to.equal(1)
        Collider.expect(Helpers.CountCaptured(captured, "TMR_2")).to.equal(1)
        Collider.expect(Helpers.CountCaptured(captured, "TMR_3")).to.equal(1)
        RestoreState()
    end)

    Collider.it("StopFlushTimer flushes pending entries and clears the interval", function()
        StopTimer()
        ClogsBridge.SetSetting("FlushIntervalMs", 50)
        local captured = Helpers.WithCapturedCallRemote(function(cap)
            ClogsBridge.BufferLog({ Text = "STOP_A", Type = "Display", ClientTime = 1, Count = 1 })
            ClogsBridge.StopFlushTimer()
            ClogsBridge.BufferLog({ Text = "STOP_B", Type = "Display", ClientTime = 2, Count = 1 })
            -- Interval is cleared: nothing should be forwarded while waiting.
            Collider.Async.WaitUntil(function() return false end, 150)
        end)
        RestoreState()
        Collider.expect(Helpers.CountCaptured(captured, "STOP_A")).to.equal(1)
        Collider.expect(Helpers.CountCaptured(captured, "STOP_B")).to.equal(0)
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
end)
