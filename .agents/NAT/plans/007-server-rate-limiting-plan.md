# Implementation Plan: Server-Side Rate Limiting

## Task Reference
- **Task File**: `.agents/NAT/tasks/007-server-rate-limiting.md`
- **Task Number**: 007
- **Priority**: Medium

## Engine Assumption Register

| # | Assumption | Status | Evidence |
| :--- | :--- | :--- | :--- |
| A1 | `Server.GetTime()` returns milliseconds (used for window math) | **VERIFIED** | `StaticClasses/Server.json` (GetTime); `Server/Storage.lua:45` (`Server.GetTime() % 1000`) and `Server/Index.lua:91` already treat it as ms |
| A2 | `Player.Subscribe("Destroy", callback)` is the class-event subscription API (not `Events.Subscribe`) | **VERIFIED** | `nanos-docs-ai/verified_engine_behaviors.md` §3; collider/agent code uses `Player.Subscribe("Destroy", ...)` |
| A3 | A player object can be used as a table key for per-player state | **VERIFIED** | standard Lua; used by existing code (`Server/Storage.lua` maps by SteamID — key type irrelevant) |
| A4 | `ClogsBridge.SetSetting` validation runs on both sides; rate-limit settings are server-consumed | **VERIFIED** | `Shared/Config.lua` is shared; `SetSetting` already dispatches side hooks (plan 006 N2) |
| A5 | `Console.Warn` fires `LogEntry` only client-side; server `Console.Warn` does not re-enter any bridge path (server never subscribes `LogEntry`) | **VERIFIED** | `.agents/NAT/rules.md` §2; `verified_engine_behaviors.md` §3 (class-event subscription pattern) — warning is safe server-side |
| A6 | Player identity methods (`GetName`, `GetSteamID`) are safe to call for the warning even when rate limiting rejects early (identity derived lazily) | **VERIFIED** | existing `Server/Index.lua:18` uses them; only called on the warned player |
| A7 | Collider server tests can override module time via an injected clock function (test seam) | **VERIFIED** | collider test seams exist (`Runner.DispatchClientTests` `deps` param); a module-level clock override is the standard approach |

## Questions and Recommendations

### Blocking Questions
*(none — all 5 task questions answered)*

### Important Questions (resolved by user / task answers)

**I1 — Algorithm**: fixed-window (resets each second). Task answer: Fixed window.
**I2 — Default `MaxLogsPerSecond`**: 100 per player (task answer: OK).
**I3 — Global cap default**: disabled (`nil`) (task answer: disabled by default).
**I4 — Dropped logs**: silently drop with throttled summary warning, summary-only (task answer).
**I5 — Application order**: rate limit applied BEFORE server-side filtering (`ServerShouldAccept`) and before identity/print/store — right after payload validation (task answer: Before; task spec §4).

### Nice-to-have Questions (assumptions)
**N1 — Clock seam**: module-level `now_fn` override (nil = default `Server.GetTime()`), exposed as `ClogsBridge.RateLimitSetClock(fn)` for tests only (A7). Default function references `Server` directly per AGENTS.md (no global caching).
**N2 — State reset seam**: `ClogsBridge.RateLimitResetState()` for tests (clears per-player map + global window). No table mutation during iteration — cleanup is keyed lookup only (A3).
**N3 — Warning message**: exact task-spec text, no `[ClogsBridge]` prefix (rules.md §1): `Rate limit exceeded for <name> (<steam_id>): <dropped> logs dropped this second.`

## Prerequisites
- [ ] Tasks 001–004 + 008 implemented
- [ ] Plan 005 Step 1 (test layout migration) done — `RateLimitTests` lands in `Server/Tests/`
- [ ] Plan 006 config-validation pattern established (shared `SetSetting` integer validation)

## Implementation Steps

### Step 1: `Shared/Config.lua` — rate-limit settings + validation
**Goal**: `RateLimitEnabled`, `MaxLogsPerSecond`, `GlobalMaxLogsPerSecond` with defaults and type validation.
**Files**: `Shared/Config.lua`
**Actions**:
1. Extend the settings class annotation:
   ```lua
   ---@field RateLimitEnabled boolean Enable server-side processing rate limit (default true)
   ---@field MaxLogsPerSecond integer Max processed logs per player per second (default 100)
   ---@field GlobalMaxLogsPerSecond integer|nil Optional global cap across all players (default nil = disabled)
   ```
2. Add to `KNOWN_SETTINGS`: `"RateLimitEnabled", "MaxLogsPerSecond", "GlobalMaxLogsPerSecond"`.
3. Extend `BuildDefaultSettings()`:
   ```lua
   RateLimitEnabled = true,
   MaxLogsPerSecond = 100,
   GlobalMaxLogsPerSecond = nil,
   ```
4. Extend `IsBooleanSetting` to include `RateLimitEnabled`.
5. Add validation in `SetSetting`:
   ```lua
   if name == "MaxLogsPerSecond"
       and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
       Console.Warn("clogs: setting 'MaxLogsPerSecond' expects a positive integer")
       return false
   end
   if name == "GlobalMaxLogsPerSecond"
       and value ~= nil
       and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
       Console.Warn("clogs: setting 'GlobalMaxLogsPerSecond' expects a positive integer or nil")
       return false
   end
   ```
6. Extend `Server/Commands.lua` `HandleSet` to parse the two numeric settings (server command surface):
   ```lua
   elseif setting == "MaxLogsPerSecond" or setting == "GlobalMaxLogsPerSecond" then
       local num = tonumber(value)
       if setting == "GlobalMaxLogsPerSecond" and value == "nil" then
           parsed_value = nil
       elseif num == nil then
           Console.Warn(string.format("clogs set %s: expected a number", setting))
           return
       else
           parsed_value = num
       end
   ```
   (Extend `Server/Tests/CommandTests.lua` with the numeric-parse cases.)
**Verification**: `collider ptest clogs-bridge` — new `ConfigTests`/`CommandTests` cases pass (defaults, rejection of `-1`/`0`/`"abc"`, `nil` global, `clogs set MaxLogsPerSecond 50` round-trip).

### Step 2: `Server/RateLimit.lua` — fixed-window counters
**Goal**: Injectable-clock fixed-window rate limiter with per-player and optional global state.
**Files**: `Server/RateLimit.lua` (new), `Server/Index.lua` (require)
**Actions**:
```lua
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
---@type fun(): integer|nil
local now_fn = nil

local function Now()
    if now_fn then return now_fn() end
    return Server.GetTime()
end

---🟦 Server
---Test seam: overrides the module clock.
---@param fn fun(): integer|nil
function ClogsBridge.RateLimitSetClock(fn)
    now_fn = fn
end

---🟦 Server
---Test seam: clears all rate-limit state.
function ClogsBridge.RateLimitResetState()
    rate_states = {}
    global_state = nil
end

---🟦 Server
---Emits a throttled warning summarizing dropped logs for a player (max once per window).
---@param player Player
---@param state ClogsRateState
function ClogsBridge.RateLimitWarn(player, state)
    if state.Warned then return end
    state.Warned = true
    Console.Warn(string.format("Rate limit exceeded for %s (%s): %d logs dropped this second.",
        player:GetName(), player:GetSteamID(), state.Dropped))
end

---🟦 Server
---Returns true if a log for the given player may be processed now.
---Rolls the window when >= 1000 ms elapsed; enforces the per-player limit and
---(when configured) the global cap. Dropped logs are counted and warned once
---per window.
---@param player Player
---@return boolean allowed
function ClogsBridge.RateLimitAllow(player)
    if ClogsBridge.GetSetting("RateLimitEnabled") == false then return true end

    local now = Now()

    local state = rate_states[player]
    if not state or now - state.WindowStart >= 1000 then
        state = { WindowStart = now, Count = 0, Dropped = 0, Warned = false }
        rate_states[player] = state
    end

    local global_max = ClogsBridge.GetSetting("GlobalMaxLogsPerSecond")
    if global_max then
        if not global_state or now - global_state.WindowStart >= 1000 then
            global_state = { WindowStart = now, Count = 0, Dropped = 0, Warned = false }
        end
        if global_state.Count >= global_max then
            global_state.Dropped = global_state.Dropped + 1
            ClogsBridge.RateLimitWarn(player, global_state)
            return false
        end
        global_state.Count = global_state.Count + 1
    end

    local max = ClogsBridge.GetSetting("MaxLogsPerSecond")
    if state.Count >= max then
        state.Dropped = state.Dropped + 1
        ClogsBridge.RateLimitWarn(player, state)
        return false
    end
    state.Count = state.Count + 1
    return true
end

---🟦 Server
---Removes per-player state on disconnect (no iteration — keyed lookup).
Player.Subscribe("Destroy", function(player)
    rate_states[player] = nil
end)
```
Notes:
- Window math in ms: `now - state.WindowStart >= 1000` (A1).
- On window roll the `Dropped`/`Warned` reset so the summary warns at most once per window (N3, task §3).
- Global cap drops "regardless of per-player state" — checked before the per-player limit (task §2.3). Per-player `Dropped` stays 0 in that path; the global state owns the summary.
- `Player.Subscribe("Destroy", ...)` — class event (A2); cleanup is a nil-assignment on a keyed map (no `pairs` mutation, AGENTS.md).
- No `[ClogsBridge]` prefix on the warning (rules.md §1).
**Verification**: module loads server-side (`package reload all` clean); existing suite green.

### Step 3: `Server/Index.lua` integration
**Goal**: Apply the rate limit right after payload validation, before identity/filtering/print/store (I5).
**Files**: `Server/Index.lua`
**Actions**:
1. Add `Package.Require("Server/RateLimit.lua")` at the top (alongside Commands/Storage requires).
2. In `HandleRemoteLog`, insert after the malformed-entry validation block and before identity derivation:
   ```lua
   if not ClogsBridge.RateLimitAllow(player) then return end
   ```
   Identity (`GetPlayerIdentity`) stays lazily derived — it is never computed for dropped logs (task §4 note; A6).
**Verification**: `collider ptest clogs-bridge` — `RemoteHandlerTests` still pass (default 100/s never trips in tests); E2E flood check in plan 005 Step 6.7 proves throttling.

### Step 4: `Server/Tests/RateLimitTests.lua`
**Goal**: Deterministic unit coverage with a mocked clock and player.
**Files**: `Server/Tests/RateLimitTests.lua` (new)
**Actions**:
```lua
Collider.describe("ClogsBridge server rate limit", function()
    local now_ms = 1000000
    ClogsBridge.RateLimitSetClock(function() return now_ms end)

    local function MockPlayer(name, steam_id)
        return {
            GetName = function() return name or "Alex" end,
            GetSteamID = function() return steam_id or "76561198000000000" end,
        }
    end

    local function CaptureWarns(fn)
        local lines = {}
        local saved_warn = Console.Warn
        Console.Warn = function(msg) table.insert(lines, tostring(msg)) end
        local ok, err = pcall(fn)
        Console.Warn = saved_warn
        if not ok then error(err, 2) end
        return lines
    end
```
Tests (each restores settings + resets state in `Collider.after`/at end):
1. **Under the limit, all allowed**: `MaxLogsPerSecond = 100`; 100 sequential `RateLimitAllow(MockPlayer("P"))` calls all `true`; `Count` tracked (no warn).
2. **Over the limit dropped + counted**: 100 allowed, then 10 more → all `false`; a single warning line appears matching `Rate limit exceeded for P (...): 10 logs dropped this second.` (CaptureWarns).
3. **Window rollover resets**: advance `now_ms += 1000` → next call `true` again (new window); previous `Dropped` reset.
4. **Disabled bypasses**: `RateLimitEnabled = false` → 1000 rapid calls all `true`, no state (RateLimitResetState then calls; verify no warn).
5. **Global cap**: `GlobalMaxLogsPerSecond = 5`, per-player limit high → after 5 total allowed across two players, the 6th is dropped (regardless of per-player headroom) with the global summary warning.
6. **Warn fires at most once per window**: exceed by a lot within one window → exactly one warning; after rollover + exceed again → second warning (once per new window).
7. **Integration**: `HandleRemoteLog(MockPlayer(), entry)` with `MaxLogsPerSecond = 1` → second valid entry is dropped (not printed/stored) — verify by patching `PrintLog`/`StoreLog` capture or asserting no error and no warn beyond once.
8. **Destroy cleanup** (optional seam): can't easily fire `Player.Destroy` with a mock; assert `RateLimitResetState` clears (documented test-only) — real disconnect cleanup verified in E2E (plan 005 Step 6.6).

**Verification**: `collider ptest clogs-bridge` green (new suite), `collider ptest collider` green.

### Step 5: Regression + wrap-up
**Goal**: No behavior regression; state cleaned between tests.
**Files**: none
**Actions**:
1. Full `collider ptest clogs-bridge` (server + client).
2. Live smoke: flood 500 logs from the client; server log shows one throttled warning per window, no nil crashes, session file only holds pre-limit lines; `clogs set RateLimitEnabled false` → flood passes through (then re-enable).
3. Confirm per-player state cleanup on client disconnect (E2E — plan 005 Step 6.6).
**Verification**: suites green; live flood behavior matches the fixed-window contract.

## File Changes Summary

### New Files
- `Server/RateLimit.lua` — fixed-window per-player + global limiter, throttled warning, Destroy cleanup, test seams
- `Server/Tests/RateLimitTests.lua` — mocked-clock unit tests

### Modified Files
- `Shared/Config.lua` — 3 settings, defaults, validation
- `Server/Commands.lua` — `clogs set` numeric parsing for the two rate-limit settings (+ `status` output can include them — optional)
- `Server/Index.lua` — require `RateLimit.lua`; `RateLimitAllow` call after payload validation
- `Server/Tests/ConfigTests.lua`, `Server/Tests/CommandTests.lua` — new-setting validation/parse cases

## Testing Strategy

### Unit Tests
- `Server/Tests/RateLimitTests.lua` — allowed/dropped/rollover/disabled/global-cap/warn-once/integration

### Integration Tests
- `collider ptest clogs-bridge`, `collider ptest collider`
- Flood smoke via `client_lua_run` loop (live)

### Manual Testing
- Plan 005 Step 6.7 E2E checklist: flood behavior + throttled warning + no crash; disconnect cleanup

## Risk Assessment

### Technical Risks
- [Window math drift (Server.GetTime not strictly monotonic across rollover) ]: fixed-window tolerates sub-second overlap; `>= 1000` reset prevents stuck windows (A1).
- [Warning spam per dropped log]: `Warned` flag resets per window — at most one warning per player/window (task §3).
- [State leak across package reload]: module locals reset on reload; `Player.Destroy` cleanup covers live sessions (A3).
- [Setting `GlobalMaxLogsPerSecond` to 0/nil ambiguity]: validation rejects `< 1`; `nil` = disabled (Step 1.5).
- [Global cap drops bypass per-player counters → one-sided summary]: global state carries its own `Dropped`/warning (task §2.3 + N3).

### Dependencies
- Plan 005 Step 1 (test layout migration) — `Server/Tests/` home for `RateLimitTests`
- Plan 006 config-validation pattern (shared validation consistency)
- E2E flood verification lands in plan 005 Step 6.7

## Estimated Time
- **Estimated Time**: 2–4 hours (config 0.5h, limiter 1–1.5h, integration 0.5h, tests 1h, regression 0.25h)

## Implementation Notes & Deviations (2026-08-15, code-task)

1. **Warning semantics — deferred per-window summary**: the task text says "at most one warning per player per window" and the plan's test expects the FINAL dropped total (`10 logs dropped this second`). A warning emitted on the first drop can only report a running count, so the summary is emitted **at window roll** (first allow call of the next window) reporting the previous window's total. In live mode a `Timer.SetTimeout(1000)` completion timer is scheduled on the first drop so a one-shot flood that ends without further entries still emits its single summary; under the injected test clock the timer is skipped and the roll path emits it.
2. **`RateLimitSetClock` + summary timer interplay**: reserving `state.Warned = true` inside `ScheduleSummary` (not in the drop path) keeps the roll path working in test mode; the timer emits directly via `EmitWarning` since the reservation would otherwise block its own fire.
3. **Live flood smoke verified**: 500 logs from the client → ~98 processed, 402 dropped, single warning `Rate limit exceeded for Voltaism (76561197972837186): 402 logs dropped this second.`
4. **`clogs status`** now prints the buffering and rate-limit settings (small extension beyond the plan).

## Next Steps
- [x] Answer questions above (all answered by user)
- [x] Review and approve the plan
- [x] Begin implementation via `code-task`
