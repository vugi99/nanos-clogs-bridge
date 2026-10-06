# Task 011: Dev Mode That Reports Rate-Limit Drops in the Console

## Title
Dev Mode That Reports Rate-Limit Drops in the Console

## Objective
Add a server-only "dev mode" setting that makes server-side rate-limit activity visible in the console, so a developer can see exactly how many logs were dropped per player per window instead of a single throttled warning.

## Functional Specifications

### Background
`Server/RateLimit.lua` already counts drops per window (`ClogsRateState.Dropped`) and emits one throttled `Console.Warn` per player per window (`EmitWarning` → `RateLimitWarn`/`ScheduleSummary`). This single warning is easy to miss and does not report the processed-vs-dropped split, nor the global-cap drops. The goal is an opt-in dev mode that surfaces a **per-window rate-limit report** to the console.

### Requirements
1. Add a new **server-only** boolean setting `RateLimitReport` (default `false`) to `Shared/Config.lua`:
   - Add to `KNOWN_SETTINGS`.
   - Add to `BuildDefaultSettings` (`RateLimitReport = false`).
   - Add to `IsBooleanSetting`.
   - It is NOT a client-consumed setting (do not add to `CLIENT_SETTINGS`).
2. When `RateLimitReport` is `true`, `ClogsBridge.RateLimitAllow` must emit a per-window report to the console at the end of each rate window (for any player that had at least one dropped log, and — when `GlobalMaxLogsPerSecond` is set — for the global cap). The report should include, minimally:
   - player identity label: `Name (SteamID, ID: <id>)` — SteamID and player ID are required because offline dev clients share the same name and SteamID (or `global` for the global cap),
   - logs processed (`Count`) and dropped (`Dropped`) in that window.
   Format example (no `[ClogsBridge]`/`[clogs-bridge]` prefix per package rules):
   `Rate limit window: <player> processed=<count> dropped=<dropped>.`
   The existing throttled warning (`Rate limit exceeded for ...`) is updated to use the same identity label (SteamID + player ID) so the two lines can be correlated per player.
3. When `RateLimitReport` is `false`, preserve the current throttled-warning behavior (single warning per player per window; no report lines). Note: the warning's identity label still gains the player ID (see requirement 2) — this is unconditional and not gated by `RateLimitReport`.
4. The report must respect the existing injected-clock test seam (`ClogsBridge.RateLimitSetClock`) so the behavior is deterministically testable without real timers.
5. Update `HandleStatus` (`Server/Commands.lua`) to print the new setting with a `[server-only]` suffix.

### Files
- `Shared/Config.lua` — register the `RateLimitReport` setting.
- `Server/RateLimit.lua` — report per-window drop summaries when enabled.
- `Server/Commands.lua` — parse `RateLimitReport` as a boolean in `clogs set` and surface the setting in `clogs status`.
- `Server/Tests/RateLimitTests.lua` — new tests for the report output.
- `Server/Tests/ConfigTests.lua` — new test for the setting registration/default.
- `README.md` — document the new setting in the rate-limit table.

## Acceptance Criteria
- [ ] `clogs set RateLimitReport true` accepts the value; `clogs set RateLimitReport banana` is rejected with a boolean-type warning.
- [ ] With `RateLimitReport` on, a player that exceeds `MaxLogsPerSecond` produces a per-window report line naming the player and the processed/dropped counts (verified via the injected clock in `RateLimitTests`).
- [ ] With `GlobalMaxLogsPerSecond` set and exceeded, a global-cap report is emitted too.
- [ ] With `RateLimitReport` off, the behavior matches the previous throttled single-warning behavior (no extra report lines).
- [ ] `clogs status` shows `RateLimitReport=<value> [server-only]`.
- [ ] The new tests pass via `collider ptest clogs-bridge` (server side) without regressing `RateLimitTests`/`ConfigTests`.
- [ ] The README rate-limit table lists `RateLimitReport` with default `false` and a one-line description.

## Guidance

### File Locations
- `Shared/Config.lua:26` (`KNOWN_SETTINGS`), `:49` (`BuildDefaultSettings`), `:93` (`IsBooleanSetting`).
- `Server/RateLimit.lua:71` (`RateLimitWarn`), `:95` (`ScheduleSummary`), `:115` (`RateLimitAllow`).
- `Server/Commands.lua:93` (`HandleStatus`).

### Code Pattern
```lua
-- Shared/Config.lua
function ClogsBridge.BuildDefaultSettings()
    return {
        -- ...
        RateLimitEnabled = true,
        MaxLogsPerSecond = 100,
        GlobalMaxLogsPerSecond = nil,
        RateLimitReport = false,
    }
end
```
```lua
-- Server/RateLimit.lua
local function ReportWindow(player, state, scope)
    if ClogsBridge.GetSetting("RateLimitReport") ~= true then return end
    if not state or state.Dropped == 0 then return end
    Console.Log(string.format("Rate limit window: %s processed=%d dropped=%d.",
        scope, state.Count, state.Dropped))
end
```
(Integrate `ReportWindow` into the existing `SummarizeWindow` roll path so it fires once per window.)

### Naming Conventions
- Setting name `RateLimitReport` (PascalCase, matches existing setting names).
- snake_case locals; no `[ClogsBridge]`/`[clogs-bridge]` log prefixes.

### Verification Approach (live)
1. `clogs set RateLimitReport true`, `clogs set MaxLogsPerSecond 10`.
2. Run a noisy client test (`collider ptest <pkg>`) and confirm per-window `Rate limit window:` lines appear in the server log (`logs --target server --grep "Rate limit window"`).
3. `clogs set RateLimitReport false` and confirm the report lines stop (only the throttled warning remains).

## Questions for the Implementer
1. Report granularity: per-window-per-player summary (recommended) vs. an immediate line on each dropped log (noisier)? The latter defeats the purpose of a rate limiter.
A: recommended
2. Should the report fire only when `Dropped > 0`, or also report fully-processed windows for observability? (Recommend: only when `Dropped > 0` to keep it quiet.)
A: Dropped > 0
3. Setting name: `RateLimitReport` (recommended) vs. `DevMode` (broader, could later cover other diagnostics)? Recommend a narrowly-scoped name.
A: RateLimitReport
4. Should `RateLimitReport` be persisted via `[custom_settings]` like other server-only settings? (Recommend: yes, it flows through `ApplyCustomSettings` automatically since it is a known setting.)
A: yes
5. Player identity in the report (and in the rate-limit warning)? Dev setups run multiple **offline** clients that share the same name and SteamID, so `Name (SteamID)` is ambiguous. Recommend tagging with SteamID AND player ID.
A: tag the players with their steamid and player ID — format `Name (SteamID, ID: <id>)`, applied to both the report scope and the existing rate-limit warning.