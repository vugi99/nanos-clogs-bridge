-- Server/RateLimit.lua
-- Fixed-window per-player (and optional global) rate limiting for forwarded logs.

---🟦 Server
---Per-player rate window state.
---@class ClogsRateState
---@field WindowStart integer Window start time (ms)
---@field Count integer Processed logs in the current window
---@field Dropped integer Dropped logs in the current window
---@field Warned boolean Whether the throttled warning already fired this window

---🟦 Server
---Per-player state map (keyed by Player).
---@type table<Player, ClogsRateState>
local rate_states = {}

---🟦 Server
---Global window state (only used when GlobalMaxLogsPerSecond is set).
---@type ClogsRateState|nil
local global_state = nil

---🟦 Server
---Injectable clock (ms). nil = use Server.GetTime().
---@type (fun(): integer)|nil
local now_fn = nil

---🟦 Server
---Pending summary timers keyed by their window state (one per window, so
---concurrent flooders each get their own summary).
---@type table<ClogsRateState, integer>
local summary_timers = {}

---🟦 Server
---Resolves the current time in milliseconds.
---@return integer now
local function Now()
    if now_fn then return now_fn() end
    return Server.GetTime()
end

---🟦 Server
---Test seam: overrides the module clock.
---@param fn (fun(): integer)|nil
function ClogsBridge.RateLimitSetClock(fn)
    now_fn = fn
end

---🟦 Server
---Test seam: clears all rate-limit state, pending summary timers and the
---injected clock, so a test run can never leave the live limiter on a frozen
---clock or with orphaned timers.
function ClogsBridge.RateLimitResetState()
    for _, timer_id in pairs(summary_timers) do
        Timer.ClearTimeout(timer_id)
    end
    summary_timers = {}
    rate_states = {}
    global_state = nil
    now_fn = nil
end

---🟦 Server
---Builds a disambiguating identity label for a player (name + SteamID + player ID).
---@param player Player
---@return string label
local function PlayerLabel(player)
    return string.format("%s (%s, ID: %d)", player:GetName(), player:GetSteamID(), player:GetID())
end

---🟦 Server
---Emits the throttled warning text (no guard; callers enforce once-per-window).
---@param player Player
---@param state ClogsRateState
local function EmitWarning(player, state)
    Console.Warn(string.format("Rate limit exceeded for %s: %d logs dropped this second.",
        PlayerLabel(player), state.Dropped))
end

---🟦 Server
---Emits a per-window rate-limit report line (opt-in dev mode).
---@param scope string Player identity label or "global"
---@param state ClogsRateState Window state
local function ReportWindow(scope, state)
    if ClogsBridge.GetSetting("RateLimitReport") ~= true then return end
    if not state or state.Dropped == 0 then return end
    Console.Log(string.format("Rate limit window: %s processed=%d dropped=%d.",
        scope, state.Count, state.Dropped))
end

---🟦 Server
---Emits a throttled warning summarizing dropped logs for a player (max once per window).
---@param player Player
---@param state ClogsRateState
function ClogsBridge.RateLimitWarn(player, state)
    if state.Warned then return end
    state.Warned = true
    EmitWarning(player, state)
end

---🟦 Server
---Emits the window's drop summary when it dropped logs and has not warned yet.
---@param player Player
---@param state ClogsRateState|nil Window state, nil for fresh states
---@param scope string Player identity label or "global"
local function SummarizeWindow(player, state, scope)
    if state and state.Dropped > 0 then
        ClogsBridge.RateLimitWarn(player, state)
        ReportWindow(scope, state)
    end
end

---🟦 Server
---Schedules a summary for the window that just started dropping logs. The
---timer fires about a window later, so even a one-shot flood that ends without
---further entries still emits its single summary. Timers are keyed per window
---state, so concurrent flooders each get their own summary. Under an injected
---clock (tests) no timer is used: the roll path emits the summary instead, so
---the Warned flag is only reserved here (not in the drop path).
---@param player Player
---@param state ClogsRateState Current window state
---@param scope string Player identity label or "global"
local function ScheduleSummary(player, state, scope)
    if now_fn then return end
    if summary_timers[state] then return end
    if state.Warned then return end
    state.Warned = true
    summary_timers[state] = Timer.SetTimeout(function()
        summary_timers[state] = nil
        if player:IsValid() then
            EmitWarning(player, state)
            ReportWindow(scope, state)
        end
    end, 1000)
end

---🟦 Server
---Returns true if a log for the given player may be processed now.
---Rolls the window when >= 1000 ms elapsed; enforces the per-player limit and
---(when configured) the global cap. Dropped logs are counted and summarized in
---a single warning per window.
---@param player Player
---@return boolean allowed
function ClogsBridge.RateLimitAllow(player)
    if ClogsBridge.GetSetting("RateLimitEnabled") == false then return true end

    local now = Now()

    local state = rate_states[player]
    if not state or now - state.WindowStart >= 1000 then
        SummarizeWindow(player, state, PlayerLabel(player))
        state = { WindowStart = now, Count = 0, Dropped = 0, Warned = false }
        rate_states[player] = state
    end

    local global_max = ClogsBridge.GetSetting("GlobalMaxLogsPerSecond")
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

    local max = ClogsBridge.GetSetting("MaxLogsPerSecond")
    if state.Count >= max then
        state.Dropped = state.Dropped + 1
        ScheduleSummary(player, state, PlayerLabel(player))
        return false
    end
    state.Count = state.Count + 1
    return true
end

---🟦 Server
---Removes per-player state on disconnect (no iteration - keyed lookup).
Player.Subscribe("Destroy", function(player)
    rate_states[player] = nil
end)
