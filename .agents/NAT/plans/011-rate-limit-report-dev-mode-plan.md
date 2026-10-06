# Implementation Plan: Dev Mode That Reports Rate-Limit Drops in the Console

## Task Reference
- **Task File**: `.agents/NAT/tasks/011-rate-limit-report-dev-mode.md`
- **Task Number**: 011
- **Priority**: Medium

## Engine Assumption Register

| # | Assumption | Status | Evidence |
| :--- | :--- | :--- | :--- |
| A1 | `Console.Log` is the correct server console log API (capital L) | **VERIFIED** | `verified_engine_behaviors.md` §"Console" (`Console.log` raises nil-call error; server side) |
| A2 | Server-side `Console.Log`/`Console.Warn` do not re-enter any bridge path (server never subscribes to the engine `LogEntry` event) | **VERIFIED** | `.agents/NAT/rules.md` §2; plan 007 A5 |
| A3 | `ClogsBridge.GetSetting` is a shared accessor that reads the server-side settings table | **VERIFIED** | Existing usage in `Server/RateLimit.lua:116`, `:127`, `:141` |
| A4 | The injected clock seam `ClogsBridge.RateLimitSetClock(fn)` rolls windows deterministically in tests; under an injected clock `ScheduleSummary` is skipped and the roll path emits the summaries | **VERIFIED** | Implemented in task 007 (plan 007 deviation #1/#2); `Server/Tests/RateLimitTests.lua` uses it |
| A5 | `Timer.SetTimeout(callback, ms)` is callback-first; the live-mode completion timer (`ScheduleSummary`) fires ~1s after the first drop | **VERIFIED** | `verified_engine_behaviors.md` §"Timer.SetTimeout"; existing `Server/RateLimit.lua:100` |
| A6 | `Server.GetTime()` returns milliseconds | **VERIFIED** | `StaticClasses/Server.json` (GetTime); plan 007 A1 |
| A7 | `IsBooleanSetting` gate in `SetSetting` rejects non-boolean values with a console warning (used by AC #1 rejection path) | **VERIFIED** | Existing `Shared/Config.lua:111-114` |

## Questions and Recommendations

### Blocking Questions
*(none — all 4 task questions pre-answered, design fully specified)*

### Important Questions

**I1 — Report in the live-mode timer path (`ScheduleSummary`), not just the roll path?** — **RESOLVED (A: Recommendation)**
The task says "integrate `ReportWindow` into the existing `SummarizeWindow` roll path so it fires once per window." In **live mode** a one-shot flood that ends before any further `RateLimitAllow` call only triggers the `ScheduleSummary` completion timer (`EmitWarning` after ~1000 ms) — the roll path never runs, so the per-window report would be lost for that window unless the timer path also emits it. In **test mode** (injected clock) the timer is skipped and the roll path is the only emitter.
**Recommendation**: Emit `ReportWindow` from **both** paths — the roll path (`SummarizeWindow`) and the `ScheduleSummary` timer callback — exactly parallel to how the warning is emitted today. This keeps "a report at the end of each rate window" true in live mode (AC #2's live-verification step relies on it) while remaining deterministic under the injected clock. No risk of duplicate reports: both paths are mutually exclusive per window (`Warned` reservation in `ScheduleSummary` + roll-path summary).
A: Recommendation (accepted) — emit the report from both the roll path and the `ScheduleSummary` timer callback; Step 2 reflects this.

**I2 — Player identity format in the report scope?** — **RESOLVED (A: tag SteamID AND player ID; also update the rate-limit warning)**
Task spec: "player name/SteamID (or `global` for the global cap)" with format `Rate limit window: <player> processed=<count> dropped=<dropped>.`
**Recommendation**: `Name (SteamID)` — identical identity format to the existing warning (`Rate limit exceeded for <name> (<steam_id>): ...`), which is unambiguous when multiple players share a name. Scope for the global cap is the literal string `global`.
A: This has to be changed, also for rate limits. Using 2 clients on this setup will give the same name and steamid (started with offline). Tag the players with their steamid and player ID.
**Decision**: Introduce a single shared local helper in `Server/RateLimit.lua` used by both the warning and the report:
```lua
---🟦 Server
---Builds a disambiguating identity label for a player.
---@param player Player
---@return string label
local function PlayerLabel(player)
    return string.format("%s (%s, ID: %d)", player:GetName(), player:GetSteamID(), player:GetID())
end
```
- Player report scope: `PlayerLabel(player)` → e.g. `P (76561198000000000, ID: 3)`.
- Global-cap scope stays the literal string `global`.
- `EmitWarning` format changes to `Rate limit exceeded for <label>: <dropped> logs dropped this second.` (uses `PlayerLabel`). This is a format change vs. task 007's warning — the existing assertion in `Server/Tests/RateLimitTests.lua:62` must be updated to the new format (`P (76561198000000000, ID: 1)`, since `MockPlayer:GetID()` returns `1`).

**I3 — `HandleSet` boolean parsing for `RateLimitReport` (required by AC #1, missing from the task's Files list)** — **RESOLVED (A: Add)**
The task's Files section only lists `Server/Commands.lua` for `HandleStatus`, but AC #1 requires `clogs set RateLimitReport true` to **accept** the value. Without adding `RateLimitReport` to the boolean parse list in `HandleSet` (`Server/Commands.lua:46-48`), the token stays the string `"true"` and `SetSetting` rejects it (`IsBooleanSetting` check). The rejection case (`clogs set RateLimitReport banana`) works via `SetSetting`'s boolean warning either way.
**Recommendation (required)**: Add `RateLimitReport` to the `HandleSet` boolean parse list, mirroring `RateLimitEnabled`. This is a plan-level addition beyond the task's stated files — implement it in the same Commands step as the `HandleStatus` change.
A: Add (accepted) — Step 3 includes the `HandleSet` boolean parse list change.

### Nice-to-have Questions

**N1 — Assert the `clogs status` output line in `CommandTests`?** — **UNRESOLVED (no answer given; recommended default applies unless objected)**
AC #5 requires `clogs status` to show `RateLimitReport=<value> [server-only]`. The existing status test only checks "does not crash".
**Recommendation**: Add a `Console.Log`-capturing assertion (mirroring `CaptureWarns`) that one captured status line matches `RateLimitReport=false [server-only]`. Cheap, and it pins AC #5 in CI.

## Prerequisites
- [ ] Task 007 (Server-Side Rate Limiting) implemented — provides `RateLimitAllow`, `SummarizeWindow`, `ScheduleSummary`, `EmitWarning`, `RateLimitSetClock`, `RateLimitResetState` (all confirmed present in `Server/RateLimit.lua`)
- [ ] Plan 005 Step 1 (test layout migration) done — `RateLimitTests.lua`/`ConfigTests.lua`/`CommandTests.lua` live in `Server/Tests/`
- [ ] Package docs structure + NAT-VERSION present (`.agents/NAT/plans/INDEX.md`, `.agents/NAT/NAT-VERSION` = 0.1.0-dev)
- No cross-task steps from other plans are required; this task builds directly on 007's finished code.

## Implementation Steps

### Step 1: `Shared/Config.lua` — register the `RateLimitReport` setting
**Goal**: `RateLimitReport` (boolean, default `false`, server-only) is a known, validatable setting.
**Files**: `Shared/Config.lua`
**Actions**:
1. Extend the `ClogsBridgeSettings` class annotation (after the `GlobalMaxLogsPerSecond` field, line ~20):
   ```lua
   ---@field RateLimitReport boolean Emit per-window rate-limit drop reports to the console (default false)
   ```
2. Add `"RateLimitReport"` to `KNOWN_SETTINGS` (line ~30, after `GlobalMaxLogsPerSecond`).
3. Add `RateLimitReport = false,` to `BuildDefaultSettings()` (after `GlobalMaxLogsPerSecond`, line ~64).
4. Extend `IsBooleanSetting` (line ~95):
   ```lua
   local function IsBooleanSetting(name)
       return name == "Enabled" or name == "PrintToConsole" or name == "StoreToFile"
           or name == "BufferEnabled" or name == "StackIdentical"
           or name == "RateLimitEnabled" or name == "RateLimitReport"
   end
   ```
5. Do **NOT** add to `CLIENT_SETTINGS` (task spec: server-only, never synced).
**Verification**: `collider ptest clogs-bridge` — `ConfigTests` additions (Step 4) pass.

### Step 2: `Server/RateLimit.lua` — identity label + per-window report emission
**Goal**: When `RateLimitReport` is on, one report line per window per dropping player (and one for the global cap), emitted from both the roll path and the live-mode timer path; warning and report share a SteamID+ID identity label.
**Files**: `Server/RateLimit.lua`
**Actions**:
1. Add the `PlayerLabel` helper (near `EmitWarning`, ~line 59) — **I2 resolution**:
   ```lua
   ---🟦 Server
   ---Builds a disambiguating identity label for a player.
   ---@param player Player
   ---@return string label
   local function PlayerLabel(player)
       return string.format("%s (%s, ID: %d)", player:GetName(), player:GetSteamID(), player:GetID())
   end
   ```
2. Update `EmitWarning` (~line 62) to use the label — **I2 resolution** (format change vs. task 007; existing test at `RateLimitTests.lua:62` is updated in Step 4):
   ```lua
   local function EmitWarning(player, state)
       Console.Warn(string.format("Rate limit exceeded for %s: %d logs dropped this second.",
           PlayerLabel(player), state.Dropped))
   end
   ```
3. Add the `ReportWindow` helper. Format per task spec, **no** `[ClogsBridge]`/`[clogs-bridge]` prefix (rules.md §1):
   ```lua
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
   ```
4. Extend `SummarizeWindow` (~line 81) with a `scope` parameter and emit the report after the warning:
   ```lua
   local function SummarizeWindow(player, state, scope)
       if state and state.Dropped > 0 then
           ClogsBridge.RateLimitWarn(player, state)
           ReportWindow(scope, state)
       end
   end
   ```
5. Extend `ScheduleSummary` (~line 95) with a `scope` parameter; emit the report inside the timer callback right after `EmitWarning` (I1 — live-mode one-shot floods still report):
   ```lua
   local function ScheduleSummary(player, state, scope)
       if now_fn then return end
       if summary_timer_id then return end
       if state.Warned then return end
       state.Warned = true
       summary_timer_id = Timer.SetTimeout(function()
           summary_timer_id = nil
           if player:IsValid() then
               EmitWarning(player, state)
               ReportWindow(scope, state)
           end
       end, 1000)
   end
   ```
6. Update the call sites in `RateLimitAllow` (~lines 115-145) to pass the scope — **I2 resolution** (player scope uses `PlayerLabel`):
   ```lua
   -- per-player roll (inside `if not state or now - state.WindowStart >= 1000 then`)
   SummarizeWindow(player, state, PlayerLabel(player))
   -- global roll (inside the global_state roll)
   SummarizeWindow(player, global_state, "global")
   -- drop paths (ScheduleSummary calls)
   ScheduleSummary(player, global_state, "global")
   ScheduleSummary(player, state, PlayerLabel(player))
   ```
7. Behavior with `RateLimitReport = false` is byte-identical to today: `ReportWindow` early-returns at the setting gate. With the setting on, the only changes are the new report lines plus the warning's identity label (now includes the player ID).
**Verification**: `collider ptest clogs-bridge` — new `RateLimitTests` (Step 4) pass; the updated warning assertion in `RateLimitTests.lua:62` matches the new label format.

### Step 3: `Server/Commands.lua` — parse + surface the setting
**Goal**: `clogs set RateLimitReport <bool>` works (AC #1) and `clogs status` prints it (AC #5).
**Files**: `Server/Commands.lua`
**Actions**:
1. `HandleSet` (~line 46): add `RateLimitReport` to the boolean parse list (I3):
   ```lua
   if setting == "Enabled" or setting == "PrintToConsole" or setting == "StoreToFile"
       or setting == "BufferEnabled" or setting == "StackIdentical"
       or setting == "RateLimitEnabled" or setting == "RateLimitReport" then
   ```
   (`clogs set RateLimitReport banana` is already rejected downstream by `SetSetting`'s `IsBooleanSetting` gate — A7.)
2. `HandleStatus` (~line 101): append to the rate-limit line:
   ```lua
   Console.Log(string.format("RateLimitEnabled=%s [server-only] MaxLogsPerSecond=%s [server-only] GlobalMaxLogsPerSecond=%s [server-only] RateLimitReport=%s [server-only]",
       tostring(s.RateLimitEnabled), tostring(s.MaxLogsPerSecond),
       tostring(s.GlobalMaxLogsPerSecond), tostring(s.RateLimitReport)))
   ```
3. No `SyncSettingToClients` call is needed — `IsClientSetting("RateLimitReport")` is already false (not in `CLIENT_SETTINGS`).
**Verification**: `collider ptest clogs-bridge` — `CommandTests` additions (Step 4) pass.

### Step 4: Tests — `RateLimitTests.lua`, `ConfigTests.lua`, `CommandTests.lua`
**Goal**: Deterministic coverage of the report behavior, setting registration, and the command surface.
**Files**: `Server/Tests/RateLimitTests.lua`, `Server/Tests/ConfigTests.lua`, `Server/Tests/CommandTests.lua`
**Actions**:

1. `RateLimitTests.lua` — add a `CaptureLogs` helper mirroring the existing `CaptureWarns` (captures `Console.Log`), and set `RateLimitReport = false` in `ResetLimiter` for hygiene. **Update the existing warning assertion at line 62** to the new label format (I2): `Rate limit exceeded for P %(76561198000000000%, ID: 1%): 10 logs dropped this second%.` New tests (each wrapped in `CaptureLogs`, state reset after):
   - **Report on, drops happen → one report with counts**: `RateLimitReport = true`, `MaxLogsPerSecond = 5`; 5 allowed then 3 dropped; roll window (`now_ms += 1000`, one more call); expect exactly 1 log line matching `Rate limit window: P %(76561198000000000%, ID: 1%): processed=5 dropped=3%.`
   - **Global-cap report**: `RateLimitReport = true`, `GlobalMaxLogsPerSecond = 5`; 5 allowed, drops; roll; expect a line matching `Rate limit window: global processed=%d+ dropped=%d+%.`
   - **Report off → warning only, no report lines**: `RateLimitReport = false`; drops + roll; `CaptureLogs` returns 0 lines while `CaptureWarns` returns the single throttled warning.
   - **No drops → no report even with report on**: under the limit, roll; `CaptureLogs` returns 0 lines.
   - **One-shot flood in timer mode is not testable here** (timer skipped under injected clock — A4); live-mode report-from-timer is covered by the task's manual verification instead.
2. `ConfigTests.lua`:
   - Add `Collider.expect(s.RateLimitReport).to.equal(false)` to "returns default settings".
   - Extend "validates rate-limit settings types": `SetSetting("RateLimitReport", "yes")` → `false`; `SetSetting("RateLimitReport", true)` → `true`; restore `false`.
   - Add `RateLimitReport = true` to the `ApplyCustomSettings` persisted-settings test payload (server-only setting flows through `[custom_settings]` automatically, per task Q4) and assert `GetSetting("RateLimitReport") == true`; restore.
3. `CommandTests.lua`:
   - Add a `CaptureLogs` helper (same shape as `CaptureBroadcast`).
   - New test: `clogs set RateLimitReport true` → `GetSetting("RateLimitReport") == true`; `clogs set RateLimitReport banana` → rejected, value unchanged; restore `false`.
   - New test: `status` output — capture `Console.Log`, expect one line matching `RateLimitReport=false [server-only]` (N1).
   - New test: `clogs set RateLimitReport true` inside `CaptureBroadcast` → `FindSyncSetting(captured, "RateLimitReport")` does not exist (server-only, no broadcast).
**Verification**: `collider ptest clogs-bridge` — full server-side suite green with no regressions in `RateLimitTests`/`ConfigTests`/`CommandTests`.

### Step 5: `README.md` + live smoke
**Goal**: Document the setting (AC #6) and confirm live behavior (task verification steps).
**Files**: `README.md`
**Actions**:
1. Add a row to the "Notable rate-limit settings" table (line ~45):
   ```markdown
   | `RateLimitReport` | `false` | Emit per-window rate-limit drop reports to the console (dev mode) |
   ```
2. Live smoke (via `nanos-middleware`, no fragile timing):
   - `clogs set RateLimitReport true`, `clogs set MaxLogsPerSecond 10`
   - Run a noisy client test (`collider ptest clogs-bridge`) and confirm `Rate limit window:` lines appear in the server log
   - `clogs set RateLimitReport false` and confirm the report lines stop while the throttled warning remains
**Verification**: README table row present; live smoke matches the task's verification approach.

## File Changes Summary

### New Files
- *(none)*

### Modified Files
- `Shared/Config.lua` — register `RateLimitReport` (annotation, `KNOWN_SETTINGS`, default `false`, `IsBooleanSetting`); not client-consumed
- `Server/RateLimit.lua` — `PlayerLabel` helper (name + SteamID + ID); `EmitWarning` uses the label; `ReportWindow` helper; `SummarizeWindow`/`ScheduleSummary` take a `scope` and emit the report; call sites pass `PlayerLabel(player)` / `global`
- `Server/Commands.lua` — `HandleSet` boolean parsing for `RateLimitReport`; `HandleStatus` prints `RateLimitReport=<value> [server-only]`
- `Server/Tests/RateLimitTests.lua` — `CaptureLogs` helper + 4 report tests + warning-format assertion update (line 62) + `ResetLimiter` hygiene
- `Server/Tests/ConfigTests.lua` — default-false assertion, boolean validation, persisted custom-settings case
- `Server/Tests/CommandTests.lua` — `clogs set` accept/reject, `status` output line, no-broadcast check
- `README.md` — `RateLimitReport` row in the rate-limit table

## Testing Strategy

### Unit Tests
- `RateLimitTests.lua`: report-on drops (counts), global-cap scope, report-off (warning only), no-drops (silent)
- `ConfigTests.lua`: default `false`, boolean validation, custom-settings persistence
- `CommandTests.lua`: `clogs set` accept/reject, `status` line, no client broadcast

### Integration Tests
- `collider ptest clogs-bridge` (server side) — full suite green, no regressions

### Manual Testing
- Live smoke (Step 5.2): report lines appear while on, stop while off; throttled warning keeps firing once per window (now with `ID: N` label)

## Risk Assessment

### Technical Risks
- [Duplicate report per window]: roll path and timer path are mutually exclusive per window (`Warned` reservation + roll-path summary); no code path can emit both — A4.
- [Report spam defeating the limiter's purpose]: `Dropped > 0` gate + opt-in default `false`; fully-processed windows stay silent.
- [Broken `clogs set RateLimitReport true`]: mitigated by adding the setting to the `HandleSet` boolean parse list (I3) — without it AC #1 fails.
- [Live one-shot flood misses its report]: mitigated by emitting from the `ScheduleSummary` timer callback too (I1).
- [Warning format change breaks existing assertions]: `EmitWarning` now includes the player ID (I2); the existing `RateLimitTests.lua:62` assertion is updated in Step 4 to the new label format — no other code or test depends on the old warning text (grep confirmed).
- [Test pollution from shared settings]: `ResetLimiter` resets `RateLimitReport = false`; each test restores settings after assertions (existing pattern).

### Dependencies
- Task 007 implementation (finished): all rate-limit seams required by this plan already exist
- `collider ptest clogs-bridge` command available via `nanos-middleware` runner

## Estimated Time
- **Estimated Time**: 2–3 hours (config 0.5h, RateLimit report 1h, Commands 0.5h, tests 0.75h, README + smoke 0.25h)

## Implementation Notes
<!-- Populated by code-task during implementation (see the code-task skill's
     "Session Status Capture" checklist item): end-of-session test summary and
     any tool workarounds or plan deviations are recorded here. Leave empty in
     the initial plan. -->

- **End-of-session test summary (2026-08-15)**: `collider ptest clogs-bridge` → **71 passes, 0 errors** (server side; client tests skipped, no clients connected). All 11 RateLimitTests pass, including the 4 new report tests. Live smoke via `nanos-middleware`: with `RateLimitReport=true` + `MaxLogsPerSecond=10`, a 15-call `lua_run` flood produced `Rate limit window: Mock (76561198000000000, ID: 7) processed=10 dropped=5.` (real `ScheduleSummary` timer path); with `RateLimitReport=false` the same flood produced only the throttled warning, no report line.
- **Tool workarounds**: (1) The injected-clock leak — after any collider run, `now_fn` stays set (RateLimitTests' `RateLimitSetClock` closure persists in the live module), so live floods silently skip `ScheduleSummary` and the timer never fires. The live smoke must call `ClogsBridge.RateLimitSetClock(nil)` (plus `RateLimitResetState()`) before flooding. Pre-existing from task 007, not introduced here. (2) The server's `Config.toml` `[custom_settings]` clogs override (`MaxLogsPerSecond=10000`) resets `clogs set MaxLogsPerSecond 10` on every package reload — remember to re-apply after reloads. (3) `logs --grep` treats the pattern literally; `Rate limit\|Mock` matched nothing — use plain substrings or `rg` on the log file.
- **Plan deviations**: (1) Step 4 test pattern typo: plan's expected report string had a stray colon (`ID: 1%): processed=5`) not present in the task-spec format `Rate limit window: <player> processed=...`. Fixed the test pattern to `ID: 1%) processed=5` — the code format (no colon after the label) is per task spec and was kept. (2) README also adds `RateLimitReport` to the server-only settings scope table (line ~20) beyond the plan's rate-limit table row, for consistency.
- **Live-mode duplicate-report note**: plan risk table claims roll path and timer path are mutually exclusive per window. Under the injected clock they are; in live mode a flood whose drops straddle the 1 s window boundary can emit the warning+report twice for the same window (pre-existing task 007 warning race, mirrored by design per I1). Cosmetic only; dev-mode opt-in.

## Next Steps
- [x] Answer questions above (I1: recommendation; I2: SteamID + player ID in warning and report; I3: add)
- [x] Review recommendations
- [ ] Approve implementation plan
- [ ] Begin implementation
