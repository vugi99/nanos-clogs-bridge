# Implementation Plan: Client Log Buffering & Identical-Log Stacking

## Task Reference
- **Task File**: `.agents/NAT/tasks/006-client-log-buffering-stacking.md`
- **Task Number**: 006
- **Priority**: Medium

## Engine Assumption Register

| # | Assumption | Status | Evidence |
| :--- | :--- | :--- | :--- |
| A1 | `Timer.SetInterval`/`SetTimeout` take the callback FIRST: `Timer.SetInterval(callback, milliseconds)` | **VERIFIED** | `nanos-docs-ai/verified_engine_behaviors.md` §6; `StaticClasses/Timer.json`; already used correctly in `Server/Storage.lua:48` |
| A2 | `Client.GetTime()` returns ms (used for `ClientTime`) | **VERIFIED** | `StaticClasses/Client.json` (GetTime), already used in `Client/Capture.lua:92` |
| A3 | The `Count` field and `(xN)` multiplier rendering ALREADY exist: `HandleLogEntry` builds `Count = 1` (`Client/Capture.lua:92`) and `FormatLogLine` appends `(x%d)` when `Count > 1` (`Server/Index.lua:39-41`, tested in `RemoteHandlerTests`) | **VERIFIED** | current source (this plan therefore does NOT re-implement them; it only adds the buffer settings/module and its tests) |
| A4 | Client tests run inside `Async.RunSession`; `Timer` works normally during client test execution | **VERIFIED** | collider `Client/Runner.lua:75` wraps runs in `Async.RunSession`; Timer is engine-global and independent of the async session |
| A5 | `Events.CallRemote` can be patched as a test double on the client (restored via pcall) | **VERIFIED-SAFE** | collider `ClientCommandTests.lua` `CaptureOutput` pattern (same technique as plan 005 Step 3) |
| A6 | `Timer.SetInterval` returns a usable interval id; `Timer.ClearInterval(id)` cancels it | **VERIFIED** | `StaticClasses/Timer.json` (ClearInterval "ID value returned by SetInterval()"); already used in `Server/Storage.lua` |
| A7 | `ClogsBridge.SetSetting` runs identically on client and server (shared module) and can dispatch side-specific hooks via nil-guarded function references | **VERIFIED** | `Shared/Config.lua` is side-agnostic; side-specific modules define functions on the same `ClogsBridge` global table |

## Questions and Recommendations

### Blocking Questions
*(none — all 5 task questions answered)*

### Important Questions (resolved by user / task answers)

**I1 — Multiplier format**: `(x5)` suffix (already implemented in `FormatLogLine`, `Server/Index.lua:39-41`). Task answer "Prefix" means keep the `(xN)` suffix form as specified in the task's format line — confirmed already implemented; no change needed.
**I2 — `ClientTime` on stack**: first occurrence preserved (task answer; the pure stacking helper keeps the first entry's `ClientTime`).
**I3 — Timer restart on `FlushIntervalMs` change**: automatic restart (task answer) via a `SetSetting` dispatch hook (A7).
**I4 — Manual flush API**: expose `ClogsBridge.Flush()` (task answer "Yes") — thin alias over `FlushBuffer`.
**I5 — `BufferEnabled` toggled off at runtime**: flush pending buffer first, then stop the timer (task answer "Yes").

### Nice-to-have Questions (assumptions)
**N1 — Stacking/format purity**: task guidance says move pure logic into `Shared/` for server-side testability. Decision: `Shared/Buffer.lua` holds the pure `BufferPush` helper (A7), `Client/Buffer.lua` holds queue + timer + forwarding.
**N2 — `SetSetting` hooks**: keep hooks minimal and nil-guarded so the shared config module stays side-agnostic:
```lua
if name == "FlushIntervalMs" and ClogsBridge.RestartFlushTimer then
    ClogsBridge.RestartFlushTimer()
end
if name == "BufferEnabled" and ClogsBridge.OnBufferEnabledChanged then
    ClogsBridge.OnBufferEnabledChanged(value)
end
```

## Prerequisites
- [ ] Tasks 001–004 + 008 implemented (bridge foundation, capture fixed)
- [ ] Collider loaded for tests; `Server/Tests/` migration from plan 005 Step 1 done (BufferTests land in `Shared/Tests/` + `Server/Tests/`)
- [ ] No duplicate `FlushWriteQueue`-style timers interfering — the client buffer timer is separate from the server storage timer

## Implementation Steps

### Step 1: `Shared/Config.lua` — new buffering settings + validation
**Goal**: `BufferEnabled`, `FlushIntervalMs`, `StackIdentical`, `BufferMaxEntries` with defaults and type validation.
**Files**: `Shared/Config.lua`
**Actions**:
1. Extend the settings class annotation:
   ```lua
   ---@field BufferEnabled boolean Buffer logs before forwarding (default true)
   ---@field FlushIntervalMs integer Periodic flush interval in ms (default 250)
   ---@field StackIdentical boolean Stack consecutive identical logs with a multiplier (default true)
   ---@field BufferMaxEntries integer Force a flush when the buffer reaches this size; never drop (default 256)
   ```
2. Add to `KNOWN_SETTINGS`: `"BufferEnabled", "FlushIntervalMs", "StackIdentical", "BufferMaxEntries"`.
3. Extend `BuildDefaultSettings()`:
   ```lua
   BufferEnabled = true,
   FlushIntervalMs = 250,
   StackIdentical = true,
   BufferMaxEntries = 256,
   ```
4. Extend `IsBooleanSetting` to include `BufferEnabled`, `StackIdentical`.
5. Add integer validation in `SetSetting` (before the final `settings[name] = value`):
   ```lua
   if (name == "FlushIntervalMs" or name == "BufferMaxEntries")
       and (type(value) ~= "number" or value < 1 or math.floor(value) ~= value) then
       Console.Warn(string.format("clogs: setting '%s' expects a positive integer", name))
       return false
   end
   ```
6. Add the side-specific dispatch hooks (N2) after `settings[name] = value`.
**Verification**: `collider ptest clogs-bridge` — new `ConfigTests` cases (positive-integer rejection, default values) pass.

### Step 2: `Shared/Buffer.lua` — pure stacking helper
**Goal**: Pure, server-testable stacking logic.
**Files**: `Shared/Buffer.lua` (new)
**Actions**:
```lua
-- Shared/Buffer.lua
-- Pure buffer/stacking helpers for the client log buffer (server-testable).

---🟨 Shared
---Pushes an entry onto a buffer, stacking consecutive identical entries.
---When stack_identical is true and the last buffered entry has the same
---Text and Type, the last entry's Count is incremented and the first
---occurrence's ClientTime is preserved.
---@param buffer ClogsLogEntry[] Destination buffer
---@param entry ClogsLogEntry Entry to add (Count defaults to 1)
---@param stack_identical boolean Whether identical consecutive entries stack
---@return boolean stacked True when the entry was stacked onto the previous one
function ClogsBridge.BufferPush(buffer, entry, stack_identical)
    entry.Count = entry.Count or 1
    local last = buffer[#buffer]
    if stack_identical and last and last.Text == entry.Text and last.Type == entry.Type then
        last.Count = last.Count + 1
        return true
    end
    table.insert(buffer, entry)
    return false
end

---🟨 Shared
---Returns true when the buffer must be flushed before adding more entries.
---@param buffer ClogsLogEntry[] Buffer
---@param max_entries integer BufferMaxEntries setting
---@return boolean should_flush
function ClogsBridge.BufferAtCapacity(buffer, max_entries)
    return #buffer >= max_entries
end
```
**Verification**: `Shared/Tests/BufferTests.lua` (Step 5) — stacking only on identical `Text`+`Type`, non-identical appends, `Count` defaults to 1, first `ClientTime` preserved, capacity check.

### Step 3: `Client/Buffer.lua` — queue, flush, timer
**Goal**: Client-side buffer state, flush forwarding, periodic timer with restart.
**Files**: `Client/Buffer.lua` (new)
**Actions**:
```lua
-- Client/Buffer.lua
-- Client-side buffering: batches forwarded entries, stacks identical logs,
-- never drops, flushes on a periodic timer or on demand.

---🟧 Client
---Buffered entries awaiting forwarding.
---@type ClogsLogEntry[]
local buffer = {}

---🟧 Client
---Id of the periodic flush interval, nil when stopped.
---@type integer|nil
local flush_timer_id = nil

---🟧 Client
---Enqueues an entry into the buffer (stacking when enabled); forces a flush
---when the buffer reaches BufferMaxEntries (never drops).
---@param entry ClogsLogEntry Entry with Count = 1
function ClogsBridge.BufferLog(entry)
    if ClogsBridge.BufferAtCapacity(buffer, ClogsBridge.GetSetting("BufferMaxEntries")) then
        ClogsBridge.FlushBuffer()
    end
    ClogsBridge.BufferPush(buffer, entry, ClogsBridge.GetSetting("StackIdentical"))
end

---🟧 Client
---Drains the buffer and forwards every queued entry to the server.
function ClogsBridge.FlushBuffer()
    if #buffer == 0 then return end

    local to_send = buffer
    buffer = {}

    for _, entry in ipairs(to_send) do
        Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
    end
end

---🟧 Client
---Public API alias for a manual flush.
function ClogsBridge.Flush()
    ClogsBridge.FlushBuffer()
end

---🟧 Client
---Starts the periodic flush interval (idempotent; re-reads FlushIntervalMs).
function ClogsBridge.StartFlushTimer()
    if flush_timer_id then return end
    flush_timer_id = Timer.SetInterval(ClogsBridge.FlushBuffer, ClogsBridge.GetSetting("FlushIntervalMs"))
end

---🟧 Client
---Stops the periodic flush interval and flushes any pending entries.
function ClogsBridge.StopFlushTimer()
    if flush_timer_id then
        Timer.ClearInterval(flush_timer_id)
        flush_timer_id = nil
    end
    ClogsBridge.FlushBuffer()
end

---🟧 Client
---Restarts the periodic flush interval with the current FlushIntervalMs.
function ClogsBridge.RestartFlushTimer()
    if not flush_timer_id then return end
    Timer.ClearInterval(flush_timer_id)
    flush_timer_id = Timer.SetInterval(ClogsBridge.FlushBuffer, ClogsBridge.GetSetting("FlushIntervalMs"))
end

---🟧 Client
---Runtime hook: toggling BufferEnabled off flushes pending entries first (I5).
---@param enabled boolean New BufferEnabled value
function ClogsBridge.OnBufferEnabledChanged(enabled)
    if not enabled then
        ClogsBridge.StopFlushTimer()
    else
        ClogsBridge.StartFlushTimer()
    end
end
```
Note: `Timer.SetInterval(callback, ms)` — callback first (A1). All `Timer`/`Events` references used directly, never localized.
**Verification**: loads cleanly; `BufferEnabled=false` path (Step 4) forwards immediately with no timer.

### Step 4: `Client/Capture.lua` + `Client/Index.lua` integration
**Goal**: Route capture through the buffer when enabled; start/stop the timer with the package lifecycle.
**Files**: `Client/Capture.lua`, `Client/Index.lua`
**Actions**:
1. `Client/Capture.lua` `HandleLogEntry` — replace the direct `Events.CallRemote` with the buffer-or-immediate branch:
   ```lua
   local entry = {
       Text = text,
       Type = ClogsBridge.LogTypeName(log_type),
       ClientTime = Client.GetTime(),
       Count = 1,
   }

   if settings.BufferEnabled then
       ClogsBridge.BufferLog(entry)
   else
       Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
   end
   ```
   (Guard order unchanged: `is_capturing` check stays first.)
2. `Client/Capture.lua` — on unload, stop the flush timer and drain the buffer (the existing `Package.Subscribe("Unload", ...)` block gains the call):
   ```lua
   Package.Subscribe("Unload", function()
       ClogsBridge.StopFlushTimer()
       if is_subscribed then
           Console.Unsubscribe("LogEntry", ClogsBridge.HandleLogEntry)
           is_subscribed = false
       end
   end)
   ```
   (`StopFlushTimer` is nil-guarded for the `BufferEnabled=false` case — it must exist; if buffering is off the timer was never started, and the pending buffer is empty.)
3. `Client/Index.lua` — start the flush timer after capture starts:
   ```lua
   Package.Require("Client/Capture.lua")
   Package.Require("Client/Buffer.lua")
   ClogsBridge.StartCapture()
   ClogsBridge.StartFlushTimer()
   ```
   (Require order: Buffer before Index's start call; Capture's unload hook must be registered before Buffer's so StopFlushTimer still exists — Buffer is required first.)
4. `Shared/Config.lua` hooks (Step 1.6) wire `SetSetting("FlushIntervalMs", ...)` → `RestartFlushTimer` and `SetSetting("BufferEnabled", false)` → `OnBufferEnabledChanged(false)` (I3, I5).
**Verification**: `package reload all` with a connected client; `clogs status`; one `Console.Log` marker lands in the server file (≤ flush interval + async write latency).

### Step 5: Co-located tests
**Goal**: Pure stacking/format covered server- and client-side; timer behavior covered client-side.
**Files**: `Shared/Tests/BufferTests.lua` (new), `Server/Tests/RemoteHandlerTests.lua` (extend), `Client/Tests/BufferTests.lua` (new)
**Actions**:
1. `Shared/Tests/BufferTests.lua` (runs both sides — pure only):
   - `BufferPush` stacks only identical `Text`+`Type` (Count increments, single entry).
   - Non-identical entries append separately.
   - `Count` defaults to 1 when absent.
   - First occurrence `ClientTime` preserved after stacking.
   - `BufferAtCapacity` boundary (== max true, < max false).
2. `Server/Tests/RemoteHandlerTests.lua` — extend the existing multiplier tests to the nil-`Count` case (backward compatibility: `FormatLogLine` omits `(xN)` when `Count` is nil or 1) — already partly covered; add the explicit nil case.
3. `Client/Tests/BufferTests.lua` (uses the A5 patch helper, same pattern as plan 005 Step 3):
   - `BufferLog` → one flush forwards all queued entries as `ClogsBridge:SubmitLog` calls and resets the buffer.
   - Stacking end-to-end: 3 identical `BufferLog` calls with `StackIdentical=true` → 1 forwarded entry with `Count=3`.
   - `BufferMaxEntries=2` → third `BufferLog` forces an immediate flush (never drop).
   - `StartFlushTimer` twice → only one interval active (flush interval 50ms; emit 3 logs, wait ≥150ms via `Collider.Async.WaitUntil`, assert exactly one forwarded entry group, no duplicates).
   - `StopFlushTimer` flushes pending entries and clears the interval (emit after stop → nothing forwarded within a wait window).
   - `ClogsBridge.Flush()` manual flush works.
   - Restore all settings (BufferMaxEntries/StackIdentical/FlushIntervalMs/BufferEnabled) after each test.
**Verification**: `collider ptest clogs-bridge` green; client tests pass via `Collider.RunClientPTest('clogs-bridge')`; `collider ptest collider` external run still clean.

### Step 6: Regression + wrap-up
**Goal**: No behavior regression; full suite green.
**Files**: none
**Actions**:
1. `collider ptest clogs-bridge` (server + client) and `collider ptest collider`.
2. Live smoke: `package reload all`, emit mixed `Console.Log`/`Console.Error` from the client, confirm server file lines and `(xN)` suffixes appear for rapid identical logs (or re-run E2E per plan 005 Step 6.7).
3. `clogs set BufferEnabled false` → immediate forwarding still works; `clogs set BufferEnabled true` → resumes buffered.
**Verification**: suites green; live smoke shows correct `(xN)` grouping and no duplicates after reload.

## File Changes Summary

### New Files
- `Shared/Buffer.lua` — pure `BufferPush`/`BufferAtCapacity` helpers (server-testable)
- `Client/Buffer.lua` — buffer queue, flush, timer, hooks, public `ClogsBridge.Flush()`
- `Shared/Tests/BufferTests.lua` — pure stacking/capacity tests (both sides)
- `Client/Tests/BufferTests.lua` — timer/flush/forwarding client tests

### Modified Files
- `Shared/Config.lua` — 4 new settings, defaults, validation, `SetSetting` side hooks
- `Client/Capture.lua` — buffer-or-immediate branch in `HandleLogEntry`; unload hook stops timer + drains
- `Client/Index.lua` — require `Client/Buffer.lua`, start flush timer on load
- `Server/Tests/RemoteHandlerTests.lua` — nil-`Count` backward-compat case

## Testing Strategy

### Unit Tests
- `Shared/Tests/BufferTests.lua` (stacking, append, default Count, ClientTime preservation, capacity)
- `Server/Tests/RemoteHandlerTests.lua` (multiplier, nil-Count)

### Integration Tests
- `Client/Tests/BufferTests.lua` (flush forwarding shape, stacking end-to-end, max-entries never-drop, single interval, stop-flush, manual `Flush()`)
- `collider ptest clogs-bridge` / `collider ptest collider`

### Manual Testing
- Live: buffered vs immediate modes via `clogs set BufferEnabled`, `(xN)` suffixes in session files, reload cleanly stops+drains

## Risk Assessment

### Technical Risks
- [Timer callback order (ms first) raises]: A1 verified — callback-first signature used throughout; tests catch any regression.
- [Flush during unload loses entries]: `StopFlushTimer` drains first (Step 4.2).
- [Setting hooks on the shared module reference client-only functions]: nil-guarded dispatch (N2, A7).
- [Client buffer tests flaky due to timer latency]: use `Collider.Async.WaitUntil` with explicit waits, never fixed sleeps; assert groups by marker, not counts (A5/A8 pattern from plan 005).
- [Buffer state leaks across `package reload all`]: module locals reset on reload; unload hook drains; verified in Step 6.3.

### Dependencies
- Task 005 (client test infrastructure + collider layout) — plan 005 Step 1 must land first for `Client/Tests/` to be the test home
- Collider (client test execution)

## Estimated Time
- **Estimated Time**: 3–5 hours (config 0.5h, shared helper 0.5h, client buffer 1–1.5h, integration 0.5h, tests 1–1.5h, regression 0.5h)

## Implementation Notes & Deviations (2026-08-15, code-task)

1. **`Server/Storage.lua` hardening**: the `File(path, false)` constructor RAISES when the session folder is missing (deleted mid-session or by tests with a live client attached). Added `OpenAppend` (pcall-guarded open, treated as a failed open) in `AppendLine`/`FlushWriteQueue` — prevents the storage flush timer from hard-raising on a removed session directory. Found when StorageTests failed with a connected client forwarding live logs during the test run.
2. **`StorageTests` cleanup**: `CleanupTempBase` now re-runs `InitSession()` after restoring `BaseDirectory` so live traffic keeps a valid real session folder (previously the live session id pointed at the deleted temp folder).
3. **Client tests are synchronous by design**: `Async.WaitUntil` only re-checks its condition when its own timeout timer fires (and returns `false` once it elapsed even if the condition became true), and stale timer pokes can hit dead coroutines when client test files run nested inside other collider sessions (collider's `ClientEnumerationTests`). All `Client/Tests/*.lua` tests drive `HandleLogEntry`/`BufferLog` synchronously instead of waiting on engine ticks — deterministic and safe under nesting.
4. **`TestHelpers.lua` require path**: test files run in the collider sandbox where the "current package" for `Package.Require` resolution is collider, so helpers are required with the package-qualified path `clogs-bridge/Client/Tests/TestHelpers.lua`.
5. **Manifest `ClientTestTimeout = 60000`**: the client suite is timer-free (fast), but the timeout is raised defensively.

## Next Steps
- [x] Answer questions above (all answered by user)
- [x] Review and approve the plan
- [x] Begin implementation via `code-task`
