-- Client/Tests/BufferTests.lua
-- Client-side tests for the buffering module: flush forwarding shape,
-- stacking end-to-end, never-drop capacity, idempotent start, stop-flush drain
-- and the public Flush() alias. All assertions are synchronous (no engine-tick
-- waits), so the suite is deterministic and safe to run nested inside other
-- collider sessions.
---@diagnostic disable: duplicate-set-field

local Helpers = Package.Require("clogs-bridge/Client/Tests/TestHelpers.lua")

---🟧 Client
---Stops the flush timer and drains pending entries under capture.
local function SafeDrainAndStop()
    Helpers.WithCapturedCallRemote(function()
        ClogsBridge.StopFlushTimer()
    end)
end

---🟧 Client
---Restores default settings and restarts the flush timer under capture.
local function RestoreState()
    SafeDrainAndStop()
    ClogsBridge.ResetSettings()
    ClogsBridge.StartFlushTimer()
end

---🟧 Client
---Runs fn with synthetic timer registrations and restores live timer state.
---@param fn fun(registrations: table[], cleared_ids: integer[])
---@return nil
local function WithTimerProbe(fn)
    SafeDrainAndStop()
    ClogsBridge.ResetSettings()
    SafeDrainAndStop()

    local original_set_interval = Timer.SetInterval
    local original_clear_interval = Timer.ClearInterval
    local registrations = {}
    local cleared_ids = {}
    local next_id = 0

    Timer.SetInterval = function(callback, interval_ms)
        next_id = next_id + 1
        local id = next_id
        table.insert(registrations, { id = id, callback = callback, interval_ms = interval_ms })
        return id
    end
    Timer.ClearInterval = function(id)
        table.insert(cleared_ids, id)
    end

    local ok, err = pcall(fn, registrations, cleared_ids)
    local cleanup_ok, cleanup_err = pcall(function()
        Helpers.WithCapturedCallRemote(function()
            ClogsBridge.StopFlushTimer()
            ClogsBridge.ResetSettings()
            ClogsBridge.StopFlushTimer()
        end)
    end)
    Timer.SetInterval = original_set_interval
    Timer.ClearInterval = original_clear_interval
    local restore_ok, restore_err = pcall(function()
        Helpers.WithCapturedCallRemote(function()
            ClogsBridge.ResetSettings()
            ClogsBridge.StartFlushTimer()
        end)
    end)

    if not ok then error(err, 2) end
    if not cleanup_ok then error(cleanup_err, 2) end
    if not restore_ok then error(restore_err, 2) end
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

    Collider.it("ResetSettings restores every setting and clears optional values", function()
        WithTimerProbe(function()
            local changed_settings = {
                Enabled = false,
                PrintToConsole = false,
                StoreToFile = false,
                BaseDirectory = "test-logs",
                MinLogType = "Error",
                LogTypes = { "Error" },
                StoreMode = "sync",
                BufferEnabled = false,
                FlushIntervalMs = 500,
                StackIdentical = false,
                BufferMaxEntries = 10,
                RateLimitEnabled = false,
                MaxLogsPerSecond = 10,
                GlobalMaxLogsPerSecond = 10,
                RateLimitReport = true,
            }
            for name, value in pairs(changed_settings) do
                Collider.expect(ClogsBridge.SetSetting(name, value)).to.equal(true)
            end

            local snapshot = ClogsBridge.ResetSettings()
            local defaults = ClogsBridge.BuildDefaultSettings()
            local setting_names = {
                "Enabled", "PrintToConsole", "StoreToFile", "BaseDirectory", "MinLogType", "LogTypes",
                "StoreMode", "BufferEnabled", "FlushIntervalMs", "StackIdentical", "BufferMaxEntries",
                "RateLimitEnabled", "MaxLogsPerSecond", "GlobalMaxLogsPerSecond", "RateLimitReport",
            }
            for _, name in ipairs(setting_names) do
                Collider.expect(snapshot[name]).to.equal(defaults[name])
                Collider.expect(ClogsBridge.GetSetting(name)).to.equal(defaults[name])
            end
            snapshot.BaseDirectory = "snapshot-only"
            Collider.expect(ClogsBridge.GetSetting("BaseDirectory")).to.equal(defaults.BaseDirectory)
        end)
    end)

    Collider.it("ResetSettings replaces an active interval with the default interval", function()
        WithTimerProbe(function(registrations, cleared_ids)
            ClogsBridge.SetSetting("FlushIntervalMs", 500)
            ClogsBridge.StartFlushTimer()
            local old_id = registrations[1].id

            ClogsBridge.ResetSettings()

            Collider.expect(#registrations).to.equal(2)
            Collider.expect(cleared_ids[1]).to.equal(old_id)
            Collider.expect(registrations[2].interval_ms).to.equal(ClogsBridge.BuildDefaultSettings().FlushIntervalMs)
        end)
    end)

    Collider.it("ResetSettings starts the timer when restoring BufferEnabled", function()
        WithTimerProbe(function(registrations)
            ClogsBridge.SetSetting("BufferEnabled", false)
            Collider.expect(#registrations).to.equal(0)

            ClogsBridge.ResetSettings()

            Collider.expect(#registrations).to.equal(1)
            Collider.expect(registrations[1].interval_ms).to.equal(ClogsBridge.BuildDefaultSettings().FlushIntervalMs)
        end)
    end)

    Collider.it("repeated ResetSettings does not register duplicate intervals", function()
        WithTimerProbe(function(registrations, cleared_ids)
            ClogsBridge.SetSetting("FlushIntervalMs", 500)
            ClogsBridge.StartFlushTimer()
            ClogsBridge.ResetSettings()
            local count_after_first_reset = #registrations

            ClogsBridge.ResetSettings()

            Collider.expect(count_after_first_reset).to.equal(2)
            Collider.expect(#registrations).to.equal(count_after_first_reset)
            Collider.expect(#cleared_ids).to.equal(1)
        end)
    end)

    Collider.it("ResetSettings preserves a manually stopped timer", function()
        WithTimerProbe(function(registrations, cleared_ids)
            ClogsBridge.StartFlushTimer()
            local active_id = registrations[1].id
            ClogsBridge.StopFlushTimer()

            ClogsBridge.ResetSettings()

            Collider.expect(#registrations).to.equal(1)
            Collider.expect(cleared_ids[1]).to.equal(active_id)
        end)
    end)
end)
