-- Server/RateLimit.lua
-- Fixed-window per-player (and optional global) rate limiting for forwarded logs.

---🟦 Server
---@class ClogsRateState
---@field WindowStart integer Window start time in milliseconds
---@field Count integer Processed logs in the current window
---@field Dropped integer Dropped logs in the current window
---@field Warned boolean Whether the current window has emitted its warning

---🟦 Server
---Creates an owned rate limiter with independent state and summary timers.
---@class ClogsRateLimitRuntime
---@field SetClock fun(fn: (fun(): integer)|nil)
---@field ResetState fun()
---@field Forget fun(player: Player)
---@field Allow fun(player: Player): boolean
---@field Warn fun(player: Player, state: ClogsRateState)
---@param dependencies? table Timer, settings and console providers
---@return ClogsRateLimitRuntime runtime Owned limiter operations
function ClogsBridge.NewRateLimitRuntime(dependencies)
    dependencies = dependencies or {}
    local timer_api = dependencies.timer_api or Timer
    local console_api = dependencies.console_api or Console
    local get_setting = dependencies.get_setting or ClogsBridge.GetSetting
    ---@type table<Player, ClogsRateState>
    local rate_states = {}
    ---@type ClogsRateState|nil
    local global_state = nil
    local now_fn = nil
    ---@type table<ClogsRateState, integer>
    local summary_timers = {}
    local generation = 0
    local runtime = {}

    ---🟦 Server
    ---Resolves the current time in milliseconds.
    ---@return integer now
    local function Now()
        if now_fn then return now_fn() end
        if dependencies.get_time then return dependencies.get_time() end
        return Server.GetTime()
    end

    ---🟦 Server
    ---Builds an identity label used in warning and summary messages.
    ---@param player Player
    ---@return string label
    local function PlayerLabel(player)
        return string.format("%s (%s, ID: %d)",
            player:GetName(), player:GetSteamID(), player:GetID())
    end

    ---🟦 Server
    ---Emits one per-player throttled warning.
    ---@param player Player
    ---@param state ClogsRateState
    function runtime.Warn(player, state)
        if state.Warned then return end
        state.Warned = true
        console_api.Warn(string.format("Rate limit exceeded for %s: %d logs dropped this second.",
            PlayerLabel(player), state.Dropped))
    end

    ---🟦 Server
    ---Emits a drop summary when dev reporting is enabled.
    ---@param scope string Player identity label or "global"
    ---@param state ClogsRateState
    local function ReportWindow(scope, state)
        if get_setting("RateLimitReport") ~= true or not state or state.Dropped == 0 then return end
        console_api.Log(string.format("Rate limit window: %s processed=%d dropped=%d.",
            scope, state.Count, state.Dropped))
    end

    ---🟦 Server
    ---Summarizes a previous window if it recorded dropped entries.
    ---@param player Player
    ---@param state ClogsRateState|nil
    ---@param scope string Player identity label or "global"
    local function SummarizeWindow(player, state, scope)
        if state and state.Dropped > 0 then
            runtime.Warn(player, state)
            ReportWindow(scope, state)
        end
    end

    ---🟦 Server
    ---Schedules the summary for a window that has begun dropping entries.
    ---@param player Player
    ---@param state ClogsRateState
    ---@param scope string Player identity label or "global"
    local function ScheduleSummary(player, state, scope)
        if now_fn or summary_timers[state] or state.Warned then return end
        state.Warned = true
        local scheduled_generation = generation
        summary_timers[state] = timer_api.SetTimeout(function()
            summary_timers[state] = nil
            if scheduled_generation ~= generation then return end
            if player:IsValid() then
                console_api.Warn(string.format("Rate limit exceeded for %s: %d logs dropped this second.",
                    PlayerLabel(player), state.Dropped))
                ReportWindow(scope, state)
            end
        end, 1000)
    end

    ---🟦 Server
    ---Injects a clock for deterministic owned tests.
    ---@param fn (fun(): integer)|nil
    function runtime.SetClock(fn)
        now_fn = fn
    end

    ---🟦 Server
    ---Clears this limiter's player records, timers and injected clock.
    function runtime.ResetState()
        generation = generation + 1
        local failures = {}
        for _, timer_id in pairs(summary_timers) do
            local ok, err = pcall(timer_api.ClearTimeout, timer_id)
            if not ok then table.insert(failures, tostring(err)) end
        end
        summary_timers = {}
        rate_states = {}
        global_state = nil
        now_fn = nil
        if #failures > 0 then error(table.concat(failures, "; "), 0) end
    end

    ---🟦 Server
    ---Removes one player's record when the owner observes disconnect.
    ---@param player Player
    function runtime.Forget(player)
        rate_states[player] = nil
    end

    ---🟦 Server
    ---Returns true when this player may be processed in the current window.
    ---@param player Player
    ---@return boolean allowed
    function runtime.Allow(player)
        if get_setting("RateLimitEnabled") == false then return true end
        local now = Now()
        local state = rate_states[player]
        if not state or now - state.WindowStart >= 1000 then
            SummarizeWindow(player, state, PlayerLabel(player))
            state = { WindowStart = now, Count = 0, Dropped = 0, Warned = false }
            rate_states[player] = state
        end

        local global_max = get_setting("GlobalMaxLogsPerSecond")
        if global_max then
            if not global_state or now - global_state.WindowStart >= 1000 then
                SummarizeWindow(player, global_state, "global")
                global_state = { WindowStart = now, Count = 0, Dropped = 0, Warned = false }
            end
            if global_state.Count >= global_max then
                global_state.Dropped = global_state.Dropped + 1
                ScheduleSummary(player, global_state, "global")
                return false
            end
            global_state.Count = global_state.Count + 1
        end

        local max = get_setting("MaxLogsPerSecond")
        if state.Count >= max then
            state.Dropped = state.Dropped + 1
            ScheduleSummary(player, state, PlayerLabel(player))
            return false
        end
        state.Count = state.Count + 1
        return true
    end

    return runtime
end

local rate_limit_runtime = ClogsBridge.NewRateLimitRuntime()

---🟦 Server
---Injects a clock into the live limiter.
---@param fn (fun(): integer)|nil
function ClogsBridge.RateLimitSetClock(fn)
    return rate_limit_runtime.SetClock(fn)
end

---🟦 Server
---Clears only the live limiter's state and summary timers.
function ClogsBridge.RateLimitResetState()
    return rate_limit_runtime.ResetState()
end

---🟦 Server
---Emits one live per-player throttled warning.
---@param player Player
---@param state ClogsRateState
function ClogsBridge.RateLimitWarn(player, state)
    return rate_limit_runtime.Warn(player, state)
end

---🟦 Server
---Returns true when a log may be processed under the live limiter.
---@param player Player
---@return boolean allowed
function ClogsBridge.RateLimitAllow(player)
    return rate_limit_runtime.Allow(player)
end

Player.Subscribe("Destroy", function(player)
    rate_limit_runtime.Forget(player)
end)
