-- Server/Tests/RateLimitTests.lua
-- Fixed-window tests use an owned limiter, settings model and synthetic timers.

---@diagnostic disable: duplicate-set-field

local Fixtures = Package.Require("clogs-bridge/Shared/TestSupport/LoggingFixtures.lua")

---🟦 Server
---@class ClogsRateLimitTimerFixture
---@field id integer
---@field callback fun()

---🟦 Server
---@class ClogsRateLimitTestFixture
---@field now_ms integer
---@field warnings string[]
---@field logs string[]
---@field cleared_timeouts integer[]
---@field timeouts ClogsRateLimitTimerFixture[]
---@field timeout_delay integer|nil
---@field next_timer_id integer
---@field settings ClogsSettingsRuntime
---@field runtime ClogsRateLimitRuntime

---🟦 Server
---Creates an isolated limiter fixture with deterministic time and output capture.
---@return ClogsRateLimitTestFixture fixture
local function NewRateLimitFixture()
    local fixture = {
        now_ms = 1000000,
        warnings = {},
        logs = {},
        cleared_timeouts = {},
        timeouts = {},
        next_timer_id = 0,
    }
    ---@cast fixture ClogsRateLimitTestFixture
    local timer_api = {}
    function timer_api.SetTimeout(callback, delay_ms)
        fixture.next_timer_id = fixture.next_timer_id + 1
        fixture.timeout_delay = delay_ms
        table.insert(fixture.timeouts, { id = fixture.next_timer_id, callback = callback })
        return fixture.next_timer_id
    end
    function timer_api.ClearTimeout(timer_id)
        table.insert(fixture.cleared_timeouts, timer_id)
    end

    fixture.settings = ClogsBridge.NewSettingsRuntime({})
    fixture.runtime = ClogsBridge.NewRateLimitRuntime({
        timer_api = timer_api,
        get_setting = fixture.settings.GetSetting,
        get_provenance = fixture.settings.GetProvenance,
        get_time = function() return fixture.now_ms end,
        console_api = {
            Warn = function(message) table.insert(fixture.warnings, tostring(message)) end,
            Log = function(message) table.insert(fixture.logs, tostring(message)) end,
        },
    })
    return fixture
end

---🟦 Server
---Configures this fixture's limit and deterministic clock.
---@param fixture ClogsRateLimitTestFixture
---@param limit? integer
---@return integer effective_limit
local function ResetLimiter(fixture, limit)
    fixture.runtime.ResetState()
    fixture.now_ms = 1000000
    fixture.settings.SetSetting("RateLimitEnabled", true)
    fixture.settings.SetSetting("MaxLogsPerSecond", limit or 5)
    fixture.settings.SetSetting("GlobalMaxLogsPerSecond", nil)
    fixture.settings.SetSetting("RateLimitReport", false)
    fixture.runtime.SetClock(function() return fixture.now_ms end)
    fixture.warnings = {}
    fixture.logs = {}
    return limit or 5
end

---🟦 Server
---Creates a player-like identity for limiter tests.
---@param name? string
---@param steam_id? string
---@return table player
local function MockPlayer(name, steam_id)
    return {
        GetID = function() return 1 end,
        GetName = function() return name or "Alex" end,
        GetSteamID = function() return steam_id or "76561198000000000" end,
        IsValid = function() return true end,
    }
end

local fixture = NewRateLimitFixture()

Collider.describe("ClogsBridge rate limit", function()
    Fixtures.RegisterLoggingSettingsHooks(fixture.settings)
    Collider.after(function()
        fixture.runtime.ResetState()
    end)

    Collider.it("under the limit all logs are allowed", function()
        local limit = ResetLimiter(fixture, 5)
        local player = MockPlayer("P")
        for _ = 1, limit do
            Collider.expect(fixture.runtime.Allow(player)).to.equal(true)
        end
    end)

    Collider.it("over the limit logs are dropped and counted once", function()
        local limit = ResetLimiter(fixture, 5)
        local player = MockPlayer("P")
        for _ = 1, limit do fixture.runtime.Allow(player) end
        for _ = 1, 10 do
            Collider.expect(fixture.runtime.Allow(player)).to.equal(false)
        end
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)

        Collider.expect(#fixture.warnings).to.equal(1)
        Collider.expect(fixture.warnings[1]).to.match(
            "Rate limit exceeded for P %(76561198000000000%, ID: 1%): 10 logs dropped this second%.")
    end)

    Collider.it("window rollover resets the counters", function()
        local limit = ResetLimiter(fixture, 5)
        local player = MockPlayer("P")
        for _ = 1, limit do fixture.runtime.Allow(player) end
        Collider.expect(fixture.runtime.Allow(player)).to.equal(false)
        fixture.now_ms = fixture.now_ms + 1000
        Collider.expect(fixture.runtime.Allow(player)).to.equal(true)
    end)

    Collider.it("RateLimitEnabled=false bypasses limiting", function()
        local limit = ResetLimiter(fixture, 5)
        fixture.settings.SetSetting("RateLimitEnabled", false)
        local player = MockPlayer("P")
        for _ = 1, limit + 10 do
            Collider.expect(fixture.runtime.Allow(player)).to.equal(true)
        end
        Collider.expect(#fixture.warnings).to.equal(0)
    end)

    Collider.it("global cap drops logs regardless of per-player headroom", function()
        ResetLimiter(fixture, 50)
        fixture.settings.SetSetting("GlobalMaxLogsPerSecond", 5)
        local player_a = MockPlayer("A")
        local player_b = MockPlayer("B")
        for _ = 1, 5 do fixture.runtime.Allow(player_a) end
        Collider.expect(fixture.runtime.Allow(player_b)).to.equal(false)
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player_a)
        Collider.expect(#fixture.warnings).to.equal(1)
    end)

    Collider.it("warning fires at most once per window", function()
        local limit = ResetLimiter(fixture, 5)
        local player = MockPlayer("P")
        for _ = 1, limit do fixture.runtime.Allow(player) end
        for _ = 1, 10 do fixture.runtime.Allow(player) end
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)
        Collider.expect(#fixture.warnings).to.equal(1)

        fixture.warnings = {}
        for _ = 1, limit do fixture.runtime.Allow(player) end
        for _ = 1, 10 do fixture.runtime.Allow(player) end
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)
        Collider.expect(#fixture.warnings).to.equal(1)
    end)

    Collider.it("HandleRemoteLog uses the injected limiter without touching live records", function()
        local live_print_to_console = ClogsBridge.GetSetting("PrintToConsole")
        local live_store_to_file = ClogsBridge.GetSetting("StoreToFile")
        ResetLimiter(fixture, 1)
        fixture.settings.SetSetting("PrintToConsole", false)
        fixture.settings.SetSetting("StoreToFile", false)
        local player = MockPlayer("P")
        local entry = { Text = "flood", Type = "Display", ClientTime = 1, Count = 1 }
        local dependencies = {
            get_setting = fixture.settings.GetSetting,
            rate_limit_allow = fixture.runtime.Allow,
            warn = function(message) table.insert(fixture.warnings, tostring(message)) end,
            get_time = function() return fixture.now_ms end,
        }
        ClogsBridge.HandleRemoteLog(player, entry, dependencies)
        Collider.expect(fixture.runtime.Allow(player)).to.equal(false)
        Collider.expect(ClogsBridge.GetSetting("PrintToConsole")).to.equal(live_print_to_console)
        Collider.expect(ClogsBridge.GetSetting("StoreToFile")).to.equal(live_store_to_file)
    end)

    Collider.it("reports processed and dropped counts when RateLimitReport is on", function()
        local limit = ResetLimiter(fixture, 5)
        fixture.settings.SetSetting("RateLimitReport", true)
        local player = MockPlayer("P")
        for _ = 1, limit do fixture.runtime.Allow(player) end
        for _ = 1, 3 do Collider.expect(fixture.runtime.Allow(player)).to.equal(false) end
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)

        Collider.expect(#fixture.logs).to.equal(1)
        Collider.expect(fixture.logs[1]).to.match(
            "Rate limit window: P %(76561198000000000%, ID: 1%) processed=5 dropped=3 "
            .. "limit=5 window=1000ms generation=%d+ reason=%S+%.")
    end)

    Collider.it("reports the global cap scope when the global limit is exceeded", function()
        ResetLimiter(fixture, 50)
        fixture.settings.SetSetting("RateLimitReport", true)
        fixture.settings.SetSetting("GlobalMaxLogsPerSecond", 5)
        local player_a = MockPlayer("A")
        local player_b = MockPlayer("B")
        for _ = 1, 5 do fixture.runtime.Allow(player_a) end
        Collider.expect(fixture.runtime.Allow(player_b)).to.equal(false)
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player_a)

        Collider.expect(#fixture.logs).to.equal(1)
        Collider.expect(fixture.logs[1]).to.match(
            "Rate limit window: global processed=%d+ dropped=%d+ limit=5 window=1000ms "
            .. "generation=%d+ reason=%S+%.")
    end)

    Collider.it("with RateLimitReport off only the throttled warning is emitted", function()
        local limit = ResetLimiter(fixture, 5)
        local player = MockPlayer("P")
        for _ = 1, limit + 5 do fixture.runtime.Allow(player) end
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)
        Collider.expect(#fixture.warnings).to.equal(1)
        Collider.expect(#fixture.logs).to.equal(0)
    end)

    Collider.it("under the limit no report is emitted when reporting is on", function()
        local limit = ResetLimiter(fixture, 5)
        fixture.settings.SetSetting("RateLimitReport", true)
        local player = MockPlayer("P")
        for _ = 1, limit - 1 do fixture.runtime.Allow(player) end
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)
        Collider.expect(#fixture.logs).to.equal(0)
    end)

    Collider.it("ResetState cancels only owned summary timers and fences late callbacks", function()
        ResetLimiter(fixture, 1)
        fixture.runtime.SetClock(nil)
        local player = MockPlayer("P")
        Collider.expect(fixture.runtime.Allow(player)).to.equal(true)
        Collider.expect(fixture.runtime.Allow(player)).to.equal(false)
        local timer = assert(fixture.timeouts[1])
        Collider.expect(assert(fixture.timeout_delay)).to.equal(1000)

        fixture.runtime.ResetState()

        Collider.expect(fixture.cleared_timeouts[1]).to.equal(timer.id)
        timer.callback()
        Collider.expect(#fixture.warnings).to.equal(0)
        Collider.expect(#fixture.logs).to.equal(0)
    end)

    Collider.it("drop summary reports the window limit, length and settings provenance", function()
        ResetLimiter(fixture, 5)
        fixture.settings.SetSetting("RateLimitReport", true, "console-override")
        local provenance = fixture.settings.GetProvenance()
        local player = MockPlayer("P")
        for _ = 1, 5 do fixture.runtime.Allow(player) end
        for _ = 1, 25 do Collider.expect(fixture.runtime.Allow(player)).to.equal(false) end
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)

        Collider.expect(#fixture.logs).to.equal(1)
        Collider.expect(fixture.logs[1]).to.match(
            "Rate limit window: P %(76561198000000000%, ID: 1%) processed=5 dropped=25 "
            .. "limit=5 window=1000ms generation=" .. provenance.Generation
            .. " reason=console%-override%.")
    end)

    Collider.it("summary keeps the limit that was active when its window opened", function()
        ResetLimiter(fixture, 5)
        fixture.settings.SetSetting("RateLimitReport", true, "console-override")
        local window_provenance = fixture.settings.GetProvenance()
        local player = MockPlayer("P")
        for _ = 1, 5 do fixture.runtime.Allow(player) end
        for _ = 1, 3 do fixture.runtime.Allow(player) end
        fixture.settings.SetSetting("MaxLogsPerSecond", 100, "console-override")
        fixture.now_ms = fixture.now_ms + 1000
        fixture.runtime.Allow(player)

        Collider.expect(#fixture.logs).to.equal(1)
        Collider.expect(fixture.logs[1]).to.match(
            "dropped=3 limit=5 window=1000ms generation=" .. window_provenance.Generation
            .. " reason=console%-override%.")
    end)

    Collider.it("a reloaded generation reports defaults and a re-applied override reproduces the control", function()
        -- A fresh owned settings/limiter pair represents the code reloaded by the package.
        local reloaded_now = 2000000
        local reloaded_logs = {}
        local reloaded = ClogsBridge.NewSettingsRuntime({})
        local reloaded_runtime = ClogsBridge.NewRateLimitRuntime({
            timer_api = {
                SetTimeout = function() return 0 end,
                ClearTimeout = function() end,
            },
            get_setting = reloaded.GetSetting,
            get_provenance = reloaded.GetProvenance,
            console_api = {
                Warn = function() end,
                Log = function(message) table.insert(reloaded_logs, tostring(message)) end,
            },
        })
        reloaded_runtime.SetClock(function() return reloaded_now end)

        local defaults = reloaded.GetProvenance()
        Collider.expect(defaults.Generation).to.equal(1)
        Collider.expect(defaults.Reason).to.equal("package-defaults")
        Collider.expect(reloaded.GetSetting("MaxLogsPerSecond")).to.equal(200)
        Collider.expect(ClogsBridge.RateLimitWindowMs).to.equal(1000)

        reloaded.SetSetting("MaxLogsPerSecond", 5, "console-override")
        reloaded.SetSetting("RateLimitReport", true, "console-override")
        local applied = reloaded.GetProvenance()
        local player = MockPlayer("P")
        for _ = 1, 5 do reloaded_runtime.Allow(player) end
        for _ = 1, 2 do Collider.expect(reloaded_runtime.Allow(player)).to.equal(false) end
        reloaded_now = reloaded_now + 1000
        reloaded_runtime.Allow(player)

        Collider.expect(#reloaded_logs).to.equal(1)
        Collider.expect(reloaded_logs[1]).to.match(
            "limit=5 window=1000ms generation=" .. applied.Generation
            .. " reason=console%-override%.")

        local restored = reloaded.ResetSettings()
        Collider.expect(restored.MaxLogsPerSecond).to.equal(200)
        Collider.expect(reloaded.GetProvenance().Reason).to.equal("reset")
        Collider.expect(reloaded.GetProvenance().Generation).to.equal(applied.Generation + 1)
    end)
end)
