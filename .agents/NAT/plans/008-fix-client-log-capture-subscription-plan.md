# Implementation Plan: Fix Client Log Capture Subscription

## Task Reference
- **Task File**: `.agents/NAT/tasks/008-fix-client-log-capture-subscription.md`
- **Task Number**: 008
- **Priority**: High

## Engine Assumption Register
| # | Assumption | Status | Evidence |
| :--- | :--- | :--- | :--- |
| A1 | Class events are subscribed via `<Class>.Subscribe`; `Events.Subscribe` only listens for custom events | **VERIFIED** | `nanos-docs-ai/verified_engine_behaviors.md` §3 `[verified 2026-08-14 · Nanos 1.151.2]`, `official/api/StaticClasses/Console.json` (event `LogEntry`, authority `both`) |
| A2 | Lua `Console.Log`/`Warn`/`Error` calls fire the `Console.LogEntry` event (not only engine-internal logs) | **VERIFIED** | Live spike `[verified 2026-08-15 · Nanos 1.151.2]`: `Console.Log` → LogType `Scripting` (5), `Console.Warn` → `ScriptingWarn` (6), `Console.Error` → `ScriptingError` (7); event fires **asynchronously** (next tick); all types covered by `LOG_TYPE_NAMES` |
| A3 | A `Console.Subscribe("LogEntry", cb)` subscription is auto-cleaned on client `package reload` | **VERIFIED-SAFE** | E2E `[verified 2026-08-15 · Nanos 1.151.2]`: after `package reload all` + `Console.Log` marker, exactly **one** line per event lands in the server file (explicit `Console.Unsubscribe` cleanup in Step 2 keeps it safe regardless of engine behavior) |

## Questions and Recommendations

### Blocking Questions

**B1 — Does `Console.Subscribe("LogEntry", ...)` fire for Lua `Console.Log`/`Console.Warn`/`Console.Error` calls, or only for engine-internal log output?** (task Q1)
- *Why it matters*: If only engine-internal logs fire the event, the one-line fix would not satisfy the acceptance criteria (`Console.Log("hello")` must appear in the server file).
- *Recommendation*: Keep the fix direction fixed (it is the only documented way to receive `LogEntry` — assumption A1), but run the Step 1 live spike **before** coding. The spike proves both that Lua console calls fire `LogEntry` and which `LogType` values they produce (the `LOG_TYPE_NAMES` map in `Shared/LogType.lua` covers all enum values, so any observed type maps to a canonical name without code changes).
- *Fallback*: If Lua `Console.Log` does NOT fire `LogEntry`, the whole capture approach is invalid — stop and re-open the task ticket with findings rather than coding.

### Important Questions

**I1 — Does the `LogEntry` subscription survive `package reload all`, or must `StartCapture` be re-invoked on the client after a reload?** (task Q2)
- *Why it matters*: On client package reload, `Capture.lua` re-executes (`is_subscribed` resets to `false`) and `Client/Index.lua` re-calls `StartCapture()`. If the engine does **not** auto-clean the previous class-event subscription, the client ends up with two live callbacks (old + new `ClogsBridge` namespace) → every log forwarded twice → duplicate lines in the server file.
- *Recommendation*: Assume the engine does **not** guarantee cleanup (fail-safe), and add an explicit cleanup inside `Client/Capture.lua`:
  ```lua
  Package.Subscribe("Unload", function()
      if is_subscribed then
          Console.Unsubscribe("LogEntry", ClogsBridge.HandleLogEntry)
          is_subscribed = false
      end
  end)
  ```
  `Console.Unsubscribe(event_name, callback)` is documented in `Console.json` ("Unsubscribes from all subscribed Events in this Class and in this Package, optionally passing the function to unsubscribe only that callback"). This keeps the file scope to `Client/Capture.lua` and is harmless if the engine already cleans up. Verified live in Step 3 (count lines in the client file after a reload).
  A: The events _should_ be unsubscribed on clogs-bridge unload, unverified.

**I2 — Acceptance criterion: "a new/updated client test (see task 005) asserts capture actually fires."** Collider does not yet support client-side test execution (confirmed by the answered questions in task 005).
- *Recommendation*: Do **not** add unrunnable `Tests/Client/*.lua` files in this task. Prove capture fires through the executable middleware E2E verification in Step 3 (a real client log round-trips to `clogs/<session>/<steamid>_<name>.log`). Leave `Tests/Client/CaptureTests.lua` / `ReentrancyTests.lua` to task 005, which is explicitly scheduled once collider supports client execution.
A: Follow recommendation.

### Nice-to-have Questions

**N1 — Two players with the same SteamID and name collide on the same output file — is per-session separation sufficient?** (task Q3)
- *Recommendation*: **No change.** A SteamID identifies one player account; the same account cannot be connected twice simultaneously, and `GetLogFilePath` keys on `SteamID + Name` (both in the file name), so distinct accounts never collide. Per-session directories already isolate sessions. Document this as resolved.
A: The same account CAN be connected twice using the server --offline parameter, and joining with 2 different clients on the same account, you can use the Player ID to make a unique key.
- **RESOLVED (implemented in this task)**: live E2E with `--offline` + 2 same-account clients confirmed the collision — both wrote to `76561197972837186_Voltaism.log`. Implemented the A-resolution: `GetLogFilePath` now produces `<steamid>_<playerid>_<name>.log` (identity already carries the server-derived `ID`), verified live: `76561197972837186_1_Voltaism.log` / `76561197972837186_2_Voltaism.log`, each containing only its own client's lines.

**N2 — Should capture forward the engine's own startup/connection log lines (potential flood at log level 2/3), or tighten filtering first?** (task Q4)
- *Recommendation*: **Out of scope for this bug fix.** The bridge's filtering already respects `MinLogType` / `LogTypes` (both client-side `ShouldForward` and server-side `ServerShouldAccept`), so operators can tighten it today. Observe flood behavior during E2E and note it in the plan; folding in automatic flood mitigation belongs in task 007 (server rate limiting) / 006 (client buffering).
A: Recommendation

## Prerequisites
- [ ] Server + middleware available: `nanos-agent-tools` package (for `lua_run`/`client_lua_run`) present in `Config.toml [game].packages`
- [ ] Tasks 001–004 implemented (bridge foundation, server handler, storage all in place — server-side path already proven by unit tests)
- [ ] No client-side `Console.Subscribe`/`Unsubscribe` yet — current state is the buggy `Events.Subscribe("LogEntry", ...)` at `Client/Capture.lua:68`

## Implementation Steps

### Step 1: Live Spike — Confirm `Console.LogEntry` fires for Lua console calls
**Goal**: Turn assumption A2 from UNVERIFIED to VERIFIED (or record a blocker) before touching code.
**Files**: none (probes via `client_lua_run`, results echo to the server console)
**Actions**:
1. Start the server and spawn a client:
   ```bash
   python nanos-middleware/scripts/runner.py server start
   python nanos-middleware/scripts/runner.py client start
   python nanos-middleware/scripts/runner.py signals wait --client-connected
   ```
2. Subscribe a probe and emit one log of each severity, returning what was captured:
   ```
   runner.py server exec "client_lua_run \"local cap = {} Console.Subscribe('LogEntry', function(text, t) table.insert(cap, tostring(t)..':'..text) end) Console.Log('CLOGS_PROBE_A') Console.Warn('CLOGS_PROBE_B') Console.Error('CLOGS_PROBE_C') return table.concat(cap, ' | ')\""
   ```
3. Read the server log: `runner.py logs --target server --since "<time>"`.
   - If the returned string contains the probe lines → A2 VERIFIED: Lua console calls fire `LogEntry`; record the observed `LogType` numeric values.
   - If empty (event fires asynchronously), re-run the probe returning after `Timer.SetTimeout(100, ...)`; if still empty → A2 refuted, stop and report to the task owner.
4. Record the result in this plan under the assumption register (update the `[verified]`-style provenance line with today's date).
**Verification**: Probe output shows `CLOGS_PROBE_A/B/C` captured with resolvable `LogType` values.

### Step 2: Fix the Subscription in `Client/Capture.lua`
**Goal**: Subscribe to the engine event on the correct static class, preserving both guards.
**Files**: `Client/Capture.lua`
**Actions**:
1. Change the subscription in `ClogsBridge.StartCapture()`:
   ```lua
   ---🟧 Client
   ---Subscribes to the LogEntry event (idempotent: warns and no-ops on re-subscribe).
   function ClogsBridge.StartCapture()
       if is_subscribed then
           BridgeWarn("clogs: capture already started; ignoring duplicate StartCapture.")
           return
       end
       is_subscribed = true
       Console.Subscribe("LogEntry", ClogsBridge.HandleLogEntry)
   end
   ```
   Notes:
   - `Console` and `Events` are top-level globals used directly (do NOT localize them) per package rules.
   - `HandleLogEntry` signature `(text: string, log_type: LogType)` already matches the documented `LogEntry` arguments; no handler changes expected.
   - Re-entrancy guard (`is_capturing`) and the single-subscription guard (`is_subscribed`) are preserved untouched.
2. Add the reload-safe cleanup (decision I1) at the bottom of the file:
   ```lua
   ---🟧 Client
   ---Unsubscribes the LogEntry listener on package unload to prevent double-subscription
   ---across `package reload all` (module locals reset, so StartCapture re-subscribes).
   Package.Subscribe("Unload", function()
       if is_subscribed then
           Console.Unsubscribe("LogEntry", ClogsBridge.HandleLogEntry)
           is_subscribed = false
       end
   end)
   ```
**Verification**: `Client/Index.lua` still loads (no change); run `package reload all` then confirm via Step 3 that one `Console.Log` produces exactly one server-side line.

### Step 3: End-to-End Verification (single + multiple clients)
**Goal**: Prove the acceptance criteria live: capture fires, reaches the per-client file, filtering is respected, no loop, idempotent start.
**Files**: none (verification only)
**Actions**:
1. `package reload all` (pushes the fixed `Capture.lua` to the connected client; clients cache Lua files — mandatory).
2. Trigger a client log and confirm it lands in the server file:
   ```bash
   runner.py server exec "client_lua_run Console.Log('clogs capture smoke test')"
   runner.py server exec "clogs status"
   ls clogs/*/                       # server root; file should no longer be empty
   ```
   Expected: `clogs/<session>/<steamid>_<name>.log` contains a header + one line containing `clogs capture smoke test`.
3. **Reload double-fire check** (resolves A3): `package reload all` again, then run one more `client_lua_run Console.Log(...)` and `wc -l` the client file. Exactly one new line per log → assumption A3 VERIFIED-safe (cleanup works / engine auto-cleans). More than one → cleanup in Step 2 is insufficient; investigate (old callback still firing) and record.
4. **Filtering respected**: `runner.py server exec "clogs set MinLogType Error"`, then emit `Console.Log('should drop')` + `Console.Error('should keep')`; confirm only the error line is stored. Reset: `clogs set MinLogType Display`.
5. **Idempotent StartCapture**: `client_lua_run "ClogsBridge.StartCapture()"` → expect the duplicate-capture warning, and no duplicate lines afterwards.
6. **Multiple concurrent clients**: spawn a second client (`runner.py client start`), emit a log from each; verify two distinct files `clogs/<session>/*.log` each containing only their own line.
7. **Re-entrancy**: the `Console.Error('should keep')` from step 4 and the `BridgeWarn` duplicate-start warning must not appear in any client file (guard works, no feedback loop). Also confirm the server's `PrintLog` output does not re-enter (server never subscribes to `LogEntry`).
**Verification**: all acceptance criteria from the task file ticked except the client-test item (resolved in I2).

### Step 4: Regression — Unit Tests & Wrap-up
**Goal**: Ensure the fix did not break server-side logic and record findings.
**Files**: none (no test code changes; see I2)
**Actions**:
1. Run the existing suite: `runner.py server exec "collider ptest clogs-bridge"` — `RemoteHandlerTests`, `StorageTests`, `FilterTests`, `ConfigTests`, `CommandTests`, `EntryTests` all green.
2. Record spike results (A2/A3) and any deviations in this plan's assumption register with today's date.
3. Optionally propose an addition to `nanos-docs-ai/verified_engine_behaviors.md` §3 confirming "Lua `Console.Log`/`Warn`/`Error` fire `Console.LogEntry`" (per the re-verification procedure) — only if A2 was confirmed.
**Verification**: `collider ptest clogs-bridge` reports all green; plan assumption register updated.

## File Changes Summary

### New Files
- none

### Modified Files
- `Client/Capture.lua` — replace `Events.Subscribe("LogEntry", ...)` with `Console.Subscribe("LogEntry", ...)` in `StartCapture`; add `Package.Subscribe("Unload", ...)` cleanup that calls `Console.Unsubscribe` and resets `is_subscribed`.

## Testing Strategy

### Unit Tests
- Existing server-side collider suite must remain green (run `collider ptest clogs-bridge`). No new unit tests: the changed behavior is an engine subscription, not testable server-side; client tests are deferred to task 005 (collider client execution unsupported).

### Integration Tests
- Live E2E via `nanos-middleware` (Step 3): single-client round-trip to file, filtering (`MinLogType Error`), idempotent `StartCapture`, reload double-fire check, multi-client file separation, re-entrancy/no-loop check.

### Manual Testing
- Steps listed in Step 3; all commands executable as written.

## Risk Assessment

### Technical Risks
- [A2 refuted — Lua console calls don't fire `LogEntry`]: stop and re-open the task; the capture approach itself is invalid (mitigated by running the spike before coding).
- [Reload double-subscription → duplicate log lines]: mitigated by explicit `Console.Unsubscribe` on `Package.Subscribe("Unload")`; verified by the Step 3 line-count check.
- [`client_lua_run` result echo unreliable for async events]: probe uses a synchronous capture-and-return; fallback uses `Timer.SetTimeout` before returning.
- [Client log reading is unreliable]: verification relies on the **server-side file** (`ls clogs/*/`, `wc -l`) and server console, never on client log reading.

### Dependencies
- Tasks 001–004 (done) — server-side receiving/storage already verified.
- Task 005 — deferred (client test execution unsupported by collider); E2E proof substituted here.
- Tasks 006/007 — future flood mitigation (N2), not required by this fix.

## Estimated Time
- **Estimated Time**: 2–3 hours (spike 0.5–1h, fix 0.5h, E2E 1–1.5h)

## Deviations & Findings (implemented 2026-08-15)

1. **Re-entrancy guard is async-broken → fixed in `BridgeWarn` (Step 2 addition).** The `LogEntry` event is delivered on the next tick (A2 spike), so a synchronous `is_capturing = false` after `Console.Warn` let the bridge's own warning be re-captured and forwarded (verified: duplicate-StartCapture warning appeared in the session file). `BridgeWarn` now clears the flag via `Timer.SetTimeout(function() is_capturing = false end, 100)` (Nanos `SetTimeout` takes callback first — confirmed from `Timer.json`; the first attempt with `(ms, fn)` raised `Expected 'function', got 'number'`). Re-verified: warning emitted but NOT captured.
2. **`GetLogFilePath` player-ID token (N1 resolution).** See N1 above. Server-side change outside the plan's original file list, per the recorded A-answer.
3. **Collider `Shared/Collider.lua` manifest added.** The collider suite recently moved to manifest-based discovery (`collider ptest` silently skips packages without `Collider.lua`); clogs-bridge had none, so the regression suite could not run. Manifest points at `Tests/Server/*.lua`. Suite now runs: **38 passes, 0 errors** (includes the two updated/added storage path tests).
4. **nanos-middleware `--client-ready` same-name fix.** With two same-account clients, `--client-ready --count 2` never satisfied because ready state was keyed by player name only. Fixed `scripts/signals.py` to count per-name with `(name, id)`-deduped increments and decrement on disconnect; added 5 unit tests (same-name ready count, partial/full disconnect, reload idempotency, connected list). Verified live against the 2-client offline server. Committed separately in the `nanos-middleware` repo (`8285bdd`).
5. **Agent-tools quirk (unrelated, recorded only):** `ipairs(Player.GetPairs())` iterates nothing (engine returns a metatable proxy), so agent-tools' targeted `client_lua_run <id>` and `list_players` rows are broken. Multi-client markers were emitted via broadcast + per-player `GetID()` guard instead.

## Next Steps
- [ ] Review and approve the plan
- [ ] Answer/confirm B1, I1, I2 (recommendations above)
- [ ] Begin implementation via `code-task`
