-- Server/Tests/RateLimitTests.lua
-- Server-side collider tests for the fixed-window rate limiter, using a mocked
-- clock so windows roll deterministically.

---@type integer
local now_ms = 1000000

local function ResetLimiter()
    ClogsBridge.RateLimitResetState()
    ClogsBridge.RateLimitSetClock(function() return now_ms end)
    ClogsBridge.SetSetting("RateLimitEnabled", true)
    ClogsBridge.SetSetting("MaxLogsPerSecond", 100)
    ClogsBridge.SetSetting("GlobalMaxLogsPerSecond", nil)
    ClogsBridge.SetSetting("RateLimitReport", false)
end

local function MockPlayer(name, steam_id)
    return {
        GetID = function() return 1 end,
        GetName = function() return name or "Alex" end,
        GetSteamID = function() return steam_id or "76561198000000000" end,
    }
end

---Runs fn with Console.Warn captured; restores it in all paths.
---@param fn fun()
---@return string[] lines Captured warning messages
local function CaptureWarns(fn)
    local lines = {}
    local saved_warn = Console.Warn
    Console.Warn = function(msg) table.insert(lines, tostring(msg)) end
    local ok, err = pcall(fn)
    Console.Warn = saved_warn
    if not ok then error(err, 2) end
    return lines
end

---Runs fn with Console.Log captured; restores it in all paths.
---@param fn fun()
---@return string[] lines Captured log messages
local function CaptureLogs(fn)
    local lines = {}
    local saved_log = Console.Log
    Console.Log = function(msg) table.insert(lines, tostring(msg)) end
    local ok, err = pcall(fn)
    Console.Log = saved_log
    if not ok then error(err, 2) end
    return lines
end

Collider.describe("ClogsBridge rate limit", function()
    Collider.it("under the limit all logs are allowed", function()
        ResetLimiter()
        local player = MockPlayer("P")
        for _ = 1, 100 do
            Collider.expect(ClogsBridge.RateLimitAllow(player)).to.equal(true)
        end
        ClogsBridge.RateLimitResetState()
    end)

    Collider.it("over the limit logs are dropped and counted once", function()
        ResetLimiter()
        local player = MockPlayer("P")
        for _ = 1, 100 do
            ClogsBridge.RateLimitAllow(player)
        end
        local lines = CaptureWarns(function()
            for _ = 1, 10 do
                Collider.expect(ClogsBridge.RateLimitAllow(player)).to.equal(false)
            end
            -- Window rollover emits the summary for the previous window.
            now_ms = now_ms + 1000
            ClogsBridge.RateLimitAllow(player)
        end)
        Collider.expect(#lines).to.equal(1)
        Collider.expect(lines[1]).to.match("Rate limit exceeded for P %(76561198000000000%, ID: 1%): 10 logs dropped this second%.")
        ClogsBridge.RateLimitResetState()
    end)

    Collider.it("window rollover resets the counters", function()
        ResetLimiter()
        local player = MockPlayer("P")
        for _ = 1, 100 do
            ClogsBridge.RateLimitAllow(player)
        end
        Collider.expect(ClogsBridge.RateLimitAllow(player)).to.equal(false)
        now_ms = now_ms + 1000
        Collider.expect(ClogsBridge.RateLimitAllow(player)).to.equal(true)
        ClogsBridge.RateLimitResetState()
    end)

    Collider.it("RateLimitEnabled=false bypasses limiting entirely", function()
        ResetLimiter()
        ClogsBridge.SetSetting("RateLimitEnabled", false)
        local player = MockPlayer("P")
        local allowed = true
        CaptureWarns(function()
            for _ = 1, 1000 do
                if not ClogsBridge.RateLimitAllow(player) then allowed = false end
            end
        end)
        Collider.expect(allowed).to.equal(true)
        ClogsBridge.RateLimitResetState()
    end)

    Collider.it("global cap drops logs regardless of per-player headroom", function()
        ResetLimiter()
        ClogsBridge.SetSetting("GlobalMaxLogsPerSecond", 5)
        local player_a = MockPlayer("A")
        local player_b = MockPlayer("B")
        local lines = CaptureWarns(function()
            for _ = 1, 5 do
                ClogsBridge.RateLimitAllow(player_a)
            end
            Collider.expect(ClogsBridge.RateLimitAllow(player_b)).to.equal(false)
            -- Window rollover emits the global summary for the previous window.
            now_ms = now_ms + 1000
            ClogsBridge.RateLimitAllow(player_a)
        end)
        Collider.expect(#lines).to.equal(1)
        ClogsBridge.RateLimitResetState()
    end)

    Collider.it("warn fires at most once per window", function()
        ResetLimiter()
        local player = MockPlayer("P")
        for _ = 1, 100 do
            ClogsBridge.RateLimitAllow(player)
        end
        local lines = CaptureWarns(function()
            for _ = 1, 50 do
                ClogsBridge.RateLimitAllow(player)
            end
            now_ms = now_ms + 1000
            ClogsBridge.RateLimitAllow(player)
        end)
        Collider.expect(#lines).to.equal(1)
        local lines_two = CaptureWarns(function()
            for _ = 1, 100 do
                ClogsBridge.RateLimitAllow(player)
            end
            for _ = 1, 50 do
                ClogsBridge.RateLimitAllow(player)
            end
            now_ms = now_ms + 1000
            ClogsBridge.RateLimitAllow(player)
        end)
        Collider.expect(#lines_two).to.equal(1)
        ClogsBridge.RateLimitResetState()
    end)

    Collider.it("HandleRemoteLog drops entries over the limit", function()
        ResetLimiter()
        ClogsBridge.SetSetting("MaxLogsPerSecond", 1)
        ClogsBridge.SetSetting("PrintToConsole", false)
        ClogsBridge.SetSetting("StoreToFile", false)
        local player = MockPlayer("P")
        local entry = { Text = "flood", Type = "Display", ClientTime = 1, Count = 1 }
        ClogsBridge.HandleRemoteLog(player, entry)
        Collider.expect(ClogsBridge.RateLimitAllow(player)).to.equal(false)
        ClogsBridge.RateLimitResetState()
        ClogsBridge.SetSetting("MaxLogsPerSecond", 100)
        ClogsBridge.SetSetting("PrintToConsole", true)
        ClogsBridge.SetSetting("StoreToFile", true)
    end)

    Collider.it("reports processed/dropped counts per window when RateLimitReport is on", function()
        ResetLimiter()
        ClogsBridge.SetSetting("RateLimitReport", true)
        ClogsBridge.SetSetting("MaxLogsPerSecond", 5)
        local player = MockPlayer("P")
        local lines = CaptureLogs(function()
            for _ = 1, 5 do
                ClogsBridge.RateLimitAllow(player)
            end
            for _ = 1, 3 do
                Collider.expect(ClogsBridge.RateLimitAllow(player)).to.equal(false)
            end
            -- Window rollover emits the report for the previous window.
            now_ms = now_ms + 1000
            ClogsBridge.RateLimitAllow(player)
        end)
        Collider.expect(#lines).to.equal(1)
        Collider.expect(lines[1]).to.match("Rate limit window: P %(76561198000000000%, ID: 1%) processed=5 dropped=3%.")
        ClogsBridge.RateLimitResetState()
        ClogsBridge.SetSetting("RateLimitReport", false)
        ClogsBridge.SetSetting("MaxLogsPerSecond", 100)
    end)

    Collider.it("reports the global cap scope when GlobalMaxLogsPerSecond is exceeded", function()
        ResetLimiter()
        ClogsBridge.SetSetting("RateLimitReport", true)
        ClogsBridge.SetSetting("GlobalMaxLogsPerSecond", 5)
        local player_a = MockPlayer("A")
        local player_b = MockPlayer("B")
        local lines = CaptureLogs(function()
            for _ = 1, 5 do
                ClogsBridge.RateLimitAllow(player_a)
            end
            Collider.expect(ClogsBridge.RateLimitAllow(player_b)).to.equal(false)
            -- Window rollover emits the global summary for the previous window.
            now_ms = now_ms + 1000
            ClogsBridge.RateLimitAllow(player_a)
        end)
        Collider.expect(#lines).to.equal(1)
        Collider.expect(lines[1]).to.match("Rate limit window: global processed=%d+ dropped=%d+%.")
        ClogsBridge.RateLimitResetState()
        ClogsBridge.SetSetting("RateLimitReport", false)
        ClogsBridge.SetSetting("GlobalMaxLogsPerSecond", nil)
    end)

    Collider.it("with RateLimitReport off only the throttled warning is emitted", function()
        ResetLimiter()
        local player = MockPlayer("P")
        local log_lines = CaptureLogs(function()
            local warn_lines = CaptureWarns(function()
                for _ = 1, 110 do
                    ClogsBridge.RateLimitAllow(player)
                end
                now_ms = now_ms + 1000
                ClogsBridge.RateLimitAllow(player)
            end)
            Collider.expect(#warn_lines).to.equal(1)
        end)
        Collider.expect(#log_lines).to.equal(0)
        ClogsBridge.RateLimitResetState()
    end)

    Collider.it("under the limit no report is emitted even with RateLimitReport on", function()
        ResetLimiter()
        ClogsBridge.SetSetting("RateLimitReport", true)
        local player = MockPlayer("P")
        local lines = CaptureLogs(function()
            for _ = 1, 10 do
                ClogsBridge.RateLimitAllow(player)
            end
            now_ms = now_ms + 1000
            ClogsBridge.RateLimitAllow(player)
        end)
        Collider.expect(#lines).to.equal(0)
        ClogsBridge.RateLimitResetState()
        ClogsBridge.SetSetting("RateLimitReport", false)
    end)
end)
