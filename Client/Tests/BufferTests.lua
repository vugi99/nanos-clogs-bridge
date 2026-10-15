-- Client/Tests/BufferTests.lua
-- Owned buffer and synthetic timer fixtures; live client queues and intervals
-- are never drained, replaced or monkeypatched by these tests.

---@diagnostic disable: duplicate-set-field

---🟧 Client
---@class ClogsBufferTimerFixture
---@field id integer
---@field callback fun()
---@field interval_ms integer

---🟧 Client
---@class ClogsBufferTestFixture
---@field forwarded ClogsLogEntry[]
---@field registrations ClogsBufferTimerFixture[]
---@field cleared_ids integer[]
---@field settings ClogsSettingsRuntime
---@field buffer ClogsBufferRuntime

---@return ClogsBufferTestFixture fixture
local function NewFixture()
    local fixture = { forwarded = {}, registrations = {}, cleared_ids = {} }
    ---@cast fixture ClogsBufferTestFixture
    local next_id = 0
    local timer_api = {}

    function timer_api.SetInterval(callback, interval_ms)
        next_id = next_id + 1
        local id = next_id
        table.insert(fixture.registrations, {
            id = id,
            callback = callback,
            interval_ms = interval_ms,
        })
        return id
    end

    function timer_api.ClearInterval(id)
        table.insert(fixture.cleared_ids, id)
    end

    local runtime
    fixture.settings = ClogsBridge.NewSettingsRuntime({
        on_buffer_enabled_changed = function(enabled)
            runtime.OnBufferEnabledChanged(enabled)
        end,
        restart_flush_timer = function()
            runtime.RestartFlushTimer()
        end,
    })
    runtime = ClogsBridge.NewBufferRuntime(
        timer_api,
        fixture.settings.GetSetting,
        function(entry)
            table.insert(fixture.forwarded, entry)
        end)
    fixture.buffer = runtime
    runtime.StartFlushTimer()
    return fixture
end

local fixture = NewFixture()
local use_initial_fixture = true

Collider.describe("ClogsBridge client buffer", function()
    Collider.before(function()
        if use_initial_fixture then
            use_initial_fixture = false
        else
            fixture = NewFixture()
        end
    end)
    Collider.after(function()
        fixture.buffer.StopFlushTimer()
    end)

    Collider.it("FlushBuffer forwards all queued entries and resets the buffer", function()
        fixture.buffer.BufferLog({ Text = "FLUSH_A", Type = "Display", ClientTime = 1, Count = 1 })
        fixture.buffer.BufferLog({ Text = "FLUSH_B", Type = "Display", ClientTime = 2, Count = 1 })
        fixture.buffer.FlushBuffer()

        Collider.expect(#fixture.forwarded).to.equal(2)
        Collider.expect(fixture.forwarded[1].Text).to.equal("FLUSH_A")
        Collider.expect(fixture.forwarded[2].Text).to.equal("FLUSH_B")
        Collider.expect(fixture.forwarded[1].Type).to.equal("Display")
    end)

    Collider.it("stacks identical entries end-to-end into one forwarded Count", function()
        fixture.settings.SetSetting("StackIdentical", true)
        fixture.buffer.BufferLog({ Text = "STACKME", Type = "Error", ClientTime = 111, Count = 1 })
        fixture.buffer.BufferLog({ Text = "STACKME", Type = "Error", ClientTime = 222, Count = 1 })
        fixture.buffer.BufferLog({ Text = "STACKME", Type = "Error", ClientTime = 333, Count = 1 })
        fixture.buffer.FlushBuffer()

        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Count).to.equal(3)
        Collider.expect(fixture.forwarded[1].ClientTime).to.equal(111)
    end)

    Collider.it("reaching BufferMaxEntries forces an immediate flush without dropping", function()
        fixture.settings.SetSetting("BufferMaxEntries", 2)
        fixture.settings.SetSetting("StackIdentical", false)
        for index = 1, 3 do
            fixture.buffer.BufferLog({
                Text = "CAP_" .. index,
                Type = "Display",
                ClientTime = index,
                Count = 1,
            })
        end
        fixture.buffer.FlushBuffer()

        Collider.expect(#fixture.forwarded).to.equal(3)
        Collider.expect(fixture.forwarded[1].Text).to.equal("CAP_1")
        Collider.expect(fixture.forwarded[2].Text).to.equal("CAP_2")
        Collider.expect(fixture.forwarded[3].Text).to.equal("CAP_3")
    end)

    Collider.it("StartFlushTimer is idempotent", function()
        fixture.buffer.StartFlushTimer()
        fixture.buffer.StartFlushTimer()
        fixture.buffer.BufferLog({ Text = "IDEM_1", Type = "Display", ClientTime = 1, Count = 1 })
        fixture.buffer.StopFlushTimer()

        Collider.expect(#fixture.registrations).to.equal(1)
        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Text).to.equal("IDEM_1")
        Collider.expect(fixture.cleared_ids[1]).to.equal(fixture.registrations[1].id)
    end)

    Collider.it("StopFlushTimer flushes only owned pending entries", function()
        fixture.buffer.BufferLog({ Text = "STOP_A", Type = "Display", ClientTime = 1, Count = 1 })
        fixture.buffer.StopFlushTimer()

        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Text).to.equal("STOP_A")
        Collider.expect(fixture.buffer.IsFlushTimerRunning()).to.equal(false)
    end)

    Collider.it("Flush is a manual flush alias", function()
        fixture.buffer.BufferLog({ Text = "MANUAL", Type = "Display", ClientTime = 1, Count = 1 })
        fixture.buffer.Flush()

        Collider.expect(#fixture.forwarded).to.equal(1)
        Collider.expect(fixture.forwarded[1].Text).to.equal("MANUAL")
    end)

    Collider.it("ResetSettings restores every setting and clears optional values", function()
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
            Collider.expect(fixture.settings.SetSetting(name, value)).to.equal(true)
        end

        local snapshot = fixture.settings.ResetSettings()
        local defaults = ClogsBridge.BuildDefaultSettings()
        for name in pairs(changed_settings) do
            Collider.expect(snapshot[name]).to.equal(defaults[name])
            Collider.expect(fixture.settings.GetSetting(name)).to.equal(defaults[name])
        end
        Collider.expect(snapshot.MinLogType).to.equal(nil)
        Collider.expect(snapshot.LogTypes).to.equal(nil)
        Collider.expect(snapshot.GlobalMaxLogsPerSecond).to.equal(nil)
        snapshot.BaseDirectory = "snapshot-only"
        Collider.expect(fixture.settings.GetSetting("BaseDirectory")).to.equal(defaults.BaseDirectory)
    end)

    Collider.it("ResetSettings restarts an active interval with the default duration", function()
        fixture.settings.SetSetting("FlushIntervalMs", 500)
        local old_id = fixture.registrations[#fixture.registrations].id
        fixture.settings.ResetSettings()

        Collider.expect(fixture.cleared_ids[#fixture.cleared_ids]).to.equal(old_id)
        Collider.expect(fixture.registrations[#fixture.registrations].interval_ms)
            .to.equal(ClogsBridge.BuildDefaultSettings().FlushIntervalMs)
    end)

    Collider.it("ResetSettings starts the interval when restoring BufferEnabled", function()
        fixture.settings.SetSetting("BufferEnabled", false)
        Collider.expect(fixture.buffer.IsFlushTimerRunning()).to.equal(false)
        local count_before_reset = #fixture.registrations

        fixture.settings.ResetSettings()

        Collider.expect(fixture.buffer.IsFlushTimerRunning()).to.equal(true)
        Collider.expect(#fixture.registrations).to.equal(count_before_reset + 1)
        Collider.expect(fixture.registrations[#fixture.registrations].interval_ms)
            .to.equal(ClogsBridge.BuildDefaultSettings().FlushIntervalMs)
    end)

    Collider.it("repeated ResetSettings does not register duplicate intervals", function()
        fixture.settings.SetSetting("FlushIntervalMs", 500)
        fixture.settings.ResetSettings()
        local count_after_first_reset = #fixture.registrations
        local cleared_after_first_reset = #fixture.cleared_ids

        fixture.settings.ResetSettings()

        Collider.expect(#fixture.registrations).to.equal(count_after_first_reset)
        Collider.expect(#fixture.cleared_ids).to.equal(cleared_after_first_reset)
    end)

    Collider.it("ResetSettings preserves a manually stopped interval", function()
        local active_id = fixture.registrations[1].id
        fixture.buffer.StopFlushTimer()

        fixture.settings.ResetSettings()

        Collider.expect(#fixture.registrations).to.equal(1)
        Collider.expect(fixture.cleared_ids[1]).to.equal(active_id)
        Collider.expect(fixture.buffer.IsFlushTimerRunning()).to.equal(false)
    end)
end)
