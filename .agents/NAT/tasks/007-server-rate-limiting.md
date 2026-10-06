# Task 007: Server-Side Rate Limiting

## Title
Server-Side Rate Limiting

## Objective
Protect the server from log flooding by rate-limiting the processing of forwarded `ClogsBridge:SubmitLog` events on a per-player (and optional global) basis, with a configurable limit, a throttled summary warning for dropped logs, and cleanup of per-player state on disconnect.

## Functional Specifications

### 1. New Settings (extend `Shared/Config.lua` defaults)
Add rate-limiting settings so the feature is toggleable via config, API, and command.

```lua
---@field RateLimitEnabled boolean Enable server-side processing rate limit (default true)
---@field MaxLogsPerSecond integer Max processed logs per player per second (default 100)
---@field GlobalMaxLogsPerSecond integer|nil Optional global cap across all players (default nil = disabled)
```

- `BuildDefaultSettings()` gains `RateLimitEnabled = true`, `MaxLogsPerSecond = 100`, `GlobalMaxLogsPerSecond = nil`.
- `SetSetting` type validation covers the new keys (boolean / positive integer / positive integer-or-nil).

### 2. `Server/RateLimit.lua`
New server module implementing a fixed-window counter per player.

```lua
---🟦 Server
---State tracking for one player's rate limit window.
---@class ClogsRateState
---@field WindowStart integer Window start time
---@field Count integer Processed logs in the current window
---@field Dropped integer Dropped logs in the current window
local ClogsRateState = {}
```

```lua
---🟦 Server
---Returns true if a log for the given player may be processed now.
---Increments counters and rolls the window as needed.
---@param player Player
---@return boolean allowed
function ClogsBridge.RateLimitAllow(player) end
```

Logic:
1. If `RateLimitEnabled` is false, always return `true` (no bookkeeping).
2. Determine the current window using a monotonic server time (e.g. `Server.GetTime()` or a Timer-based tick). When `now - state.WindowStart >= 1000`, reset `Count`/`Dropped` and set `WindowStart = now`.
3. If `state.Count >= MaxLogsPerSecond`, increment `state.Dropped` and return `false`.
4. Otherwise increment `state.Count` and return `true`.

Global cap (if `GlobalMaxLogsPerSecond` is set): maintain a single global window; if the global count is exceeded, drop regardless of per-player state.

### 3. Throttled Summary Warning
When logs are dropped, do not spam the console. Emit at most one warning per player per window (or per N seconds):

```lua
---🟦 Server
---Emits a throttled warning summarizing dropped logs for a player.
---@param player Player
---@param state ClogsRateState
function ClogsBridge.RateLimitWarn(player, state) end
```

- Message (no `[ClogsBridge]` prefix, per `.agents/NAT/rules.md`):
  `Rate limit exceeded for <name> (<steam_id>): <dropped> logs dropped this second.`
- Only warn once per player per window; reset the warned flag on window roll.

### 4. Integration into `HandleRemoteLog`
In `Server/Index.lua`, apply the rate limit right after payload validation and before filtering/printing/storage:

```lua
function ClogsBridge.HandleRemoteLog(player, entry)
    -- validate entry ...
    if not ClogsBridge.RateLimitAllow(player) then return end
    -- identity, filtering, print, store ...
end
```

- Rate limiting happens before identity derivation/filtering to minimize work on dropped logs (identity can still be derived lazily for the warning).

### 5. Lifecycle Cleanup
- `Player.Subscribe("Destroy", ...)` removes the per-player rate-limit state map entry.
- On package reload, the module-local state resets naturally (no persistence needed).

### 6. Co-located Tests
- `Tests/Server/RateLimitTests.lua`: with a mocked `player` key and a controllable clock/time source:
  - Under the limit, all logs allowed.
  - At/over the limit within one window, excess logs rejected and counted as dropped.
  - Window rollover (>= 1s) resets the count and allows logs again.
  - `RateLimitEnabled=false` bypasses limiting entirely.
  - Global cap drops logs even when per-player limits are not exceeded.
  - The throttled warning fires at most once per window per player.

## Acceptance Criteria
- [ ] `BuildDefaultSettings()` includes `RateLimitEnabled=true`, `MaxLogsPerSecond=100`, `GlobalMaxLogsPerSecond=nil`.
- [ ] `SetSetting` validates types for the new keys.
- [ ] `RateLimitAllow` returns `true` for logs under the per-player limit.
- [ ] `RateLimitAllow` returns `false` and increments a drop counter once `MaxLogsPerSecond` is reached within the same second.
- [ ] The per-player window resets after >= 1 second, allowing logs again.
- [ ] `GlobalMaxLogsPerSecond` (when set) enforces a global cap.
- [ ] `RateLimitEnabled=false` bypasses all limiting (no state kept).
- [ ] `HandleRemoteLog` calls `RateLimitAllow` before filtering/printing/storing.
- [ ] Dropped logs produce at most one throttled warning per player per window.
- [ ] Per-player state is removed on `Player.Destroy`.
- [ ] Server-side collider `RateLimitTests` pass.

## Guidance

### File Locations
- `Server/RateLimit.lua` (new), `Server/Index.lua` (integration)
- `Shared/Config.lua` (extend defaults)
- `Tests/Server/RateLimitTests.lua`

### Code Patterns
- Keep the window/clock injectable (e.g. a `GetNow()` helper) so tests can control time deterministically.
- Use `string.format` for the warning message; no `[ClogsBridge]` prefix.
- Track dropped count and warn flag in the per-player state; reset both on window roll.
- No table mutation during `pairs` iteration when cleaning up state.

### Naming Conventions
- Functions `PascalCase`; locals `snake_case`; settings keys `PascalCase`.

### Testing Approach
- Unit-test the pure limiting math with a mocked clock; integration behavior (throttling under flood) verified in task 005 E2E.

## Questions for the Implementer
1. Fixed-window (resets each second) vs. sliding window / token bucket — which algorithm is preferred? (Fixed window proposed for simplicity.)
A: Fixed window
2. Default `MaxLogsPerSecond`: is 100 per player reasonable, or should it be lower/higher?
A: Okay
3. Should a global cap default to disabled (`nil`) as proposed, or set to a concrete value?
A: disabled by default
4. Dropped logs: silently drop with a throttled summary, or also persist a count in the session file? (Summary-only proposed.)
A: Summary-only
5. Should the rate limit be applied before or after server-side filtering (`ServerShouldAccept`)? (Before, proposed, to reduce work.)
A: Before
