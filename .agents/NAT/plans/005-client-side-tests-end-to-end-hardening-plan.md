# Implementation Plan: Client-Side Tests & End-to-End Hardening

## Task Reference
- **Task File**: `.agents/NAT/tasks/005-client-side-tests-end-to-end-hardening.md`
- **Task Number**: 005
- **Priority**: Medium

## Engine Assumption Register

| # | Assumption | Status | Evidence |
| :--- | :--- | :--- | :--- |
| A1 | Collider supports client-side test execution for external packages (enumerate, load, run `Client/` + `Shared/` test files on a connected client) | **VERIFIED** | collider tasks 006/007/011/013/015/016 all `Done`; `Client/Runner.lua` `RunTestDir`/`RunTestFile` + `Collider.RunClientPTest`; `ClientEnumerationTests.lua` runs `clogs-bridge/Client/Tests` externally |
| A2 | Only `Client/` and `Shared/` folders are downloaded to real clients (root `Tests/` is not) | **VERIFIED** | `nanos-docs-ai/verified_engine_behaviors.md` §7 "Client Lua files are stored encrypted on disk": downloads match `Package.toml` + `Client/` + `Shared/` contents; `Server/` and root-level files are never downloaded |
| A3 | Client `File.GetFiles("../<pkg>/<dir>", ...)` + `Package.LoadFile` enumerate/load any downloaded package's files; `File.Exists("../<pkg>")` is a reliable guard | **VERIFIED** | `verified_engine_behaviors.md` §1 + §7 (collider client context); collider `Client/Runner.lua:131` |
| A4 | Lua `Console.Log`/`Warn`/`Error` fire `Console.LogEntry` **asynchronously** (next tick) with types `Scripting`/`ScriptingWarn`/`ScriptingError` | **VERIFIED** | plan 008 spike `[verified 2026-08-15 · Nanos 1.151.2]`; client capture tests must wait a tick before asserting |
| A5 | Static-class fields can be patched from a test (e.g. `Events.CallRemote = fn`) and restored | **VERIFIED-SAFE** | collider `Client/Tests/ClientCommandTests.lua` `CaptureOutput` patches `Console.Log/Error/Warn` fields; `pcall` restore pattern; must restore even on assertion failure |
| A6 | `Collider.Async.WaitUntil(cond, timeout_ms)` yields the running test session (client tests execute inside `Async.RunSession`) | **VERIFIED** | collider `Shared/Index.lua:76` (`Collider.Async = Async`), `Shared/Async.lua:79`; collider `Shared/Tests/RemoteEventTests.lua` uses `ExpectRemoteEvent` (WaitUntil-based) from tests on both sides |
| A7 | Remote events do not self-deliver; observing client→server traffic requires intercepting `Events.CallRemote` on the client (or server-side `ExpectRemoteEvent`) | **VERIFIED** | `verified_engine_behaviors.md` §3 "Remote events do not self-deliver" |
| A8 | `Console.Log` output from collider's own runner ("Running test file: ...") fires `LogEntry` and would be captured by the live bridge | **UNVERIFIED** | A4 implies it; client tests must assert via unique markers, never exact capture counts |
| A9 | `package reload all` pushes edited `Client/` + `Shared/` Lua files to connected clients | **VERIFIED** | `verified_engine_behaviors.md` §4 "Lua files are NOT auto-updated on the client" (reload pushes them) |

## Questions and Recommendations

### Blocking Questions
*(none — all task questions answered; user confirmed collider supports client tests)*

### Important Questions (resolved by user)

**I1 — Where do the live `ResolveDefaultMinType` mapping tests live?** (task §1.3)
- *Answer*: Client-only test file. Shared tests run on BOTH sides (`Server/Runner.lua` `GetSideFiles` puts `Shared` files in both lists) and `Client.GetLogLevel()` is client-only — a shared test would error server-side.
- *Decision*: `Client/Tests/FilterTests.lua` holds the live-level tests; `Shared/Tests/FilterTests.lua` holds pure filter logic (moved from `Tests/Server/FilterTests.lua`).

**I2 — How do client capture tests observe forwarded entries?** (task §1.1)
- *Answer*: Patch `Events.CallRemote` as a test double (collider `CaptureOutput` pattern). Server receipt is proven separately in the E2E step (§2).
- *Note*: collider's `ClientEnumerationTests.lua` runs `Collider.RunTestDir("clogs-bridge/Client/Tests")` and asserts `errors == 0` — our new client test files must be side-safe and pass under that external run too.

**I3 — Test layout: full migration to collider-style.**
- *Answer*: Move existing `Tests/Server/*.lua` (6 files) → `Server/Tests/`, drop the root `Tests/` folder, update `Shared/Collider.lua` to `Server = { "Server/Tests/*.lua" }, Client = { "Client/Tests/*.lua" }, Shared = { "Shared/Tests/*.lua" }`. New tests land in `Client/Tests/`, `Shared/Tests/`, `Server/Tests/` so `Client/` + `Shared/` content auto-downloads to clients (A2).

**I4 — The collider fixture tests must be kept.**
- *Answer*: `Client/Tests/ExternalFixtureTests.lua` is used by collider's own `ClientEnumerationTests.lua` (`Collider.RunTestDir("clogs-bridge/Client/Tests")` + `MarkExternalTestRan`/`ConsumeExternalTestRan`). It stays **unchanged**, and the `Client/Tests/*.lua` manifest pattern stays (it will run alongside the new client tests).

### Nice-to-have Questions (assumptions)
**N1 — E2E automation vs manual.** Task answers: manual, documented via `nanos-middleware`; collider cannot spawn clients from the server (future). Executable commands are listed in Step 6.

## Prerequisites
- [ ] Collider loaded in `Config.toml [game].packages` (client-side execution supported, A1) + `agent-tools` for `lua_run`/`client_lua_run`
- [ ] Tasks 001–004 + 008 implemented (bridge foundation + fixed capture subscription)
- [ ] Tasks 006 (buffering) and 007 (rate limiting) implemented — 005 E2E verifies the whole pipeline including stacking `(xN)` and rate-limit behavior; if 006/007 are not yet implemented, E2E asserts only the pre-buffering behaviors and the E2E checklist items marked `[006/007]` are skipped
- [ ] Full test migration (I3) done — see Step 1

## Implementation Steps

### Step 1: Migrate existing tests to collider-style layout
**Goal**: Existing server tests move from `Tests/Server/` to `Server/Tests/`; manifest gains all three side patterns.
**Files**: `Server/Tests/*.lua` (moved: `ConfigTests.lua`, `CommandTests.lua`, `EntryTests.lua`, `FilterTests.lua`, `RemoteHandlerTests.lua`, `StorageTests.lua`), `Shared/Collider.lua`, deleted `Tests/` folder
**Actions**:
1. `git mv` each `Tests/Server/*.lua` → `Server/Tests/` (content unchanged — they are already side-safe pure/server tests).
2. Update `Shared/Collider.lua`:
   ```lua
   return {
       Server = { "Server/Tests/*.lua" },
       Client = { "Client/Tests/*.lua" },  -- includes ExternalFixtureTests.lua (KEEP) + new client tests
       Shared = { "Shared/Tests/*.lua" },
   }
   ```
3. Create the empty `Shared/Tests/` folder (new home for pure shared tests: split `FilterTests.lua` pure logic here).
4. Do NOT touch `Client/Tests/ExternalFixtureTests.lua` (I4).
**Verification**: `runner.py server exec "collider ptest clogs-bridge"` → all server suites run from `Server/Tests/`, same pass count as before the move (record baseline count first: 38 passes, 0 errors per plan 008).

### Step 2: `Shared/Tests/FilterTests.lua` + `Client/Tests/FilterTests.lua`
**Goal**: Pure filter logic tests run on both sides; live `ResolveDefaultMinType` mapping tests run client-only (I1).
**Files**: `Shared/Tests/FilterTests.lua` (new, from migrated pure tests), `Client/Tests/FilterTests.lua` (new)
**Actions**:
1. `Shared/Tests/FilterTests.lua` — the pure tests moved from `Server/Tests/FilterTests.lua` (severity mapping, `ShouldForward` matrix, `LogTypeFromLevel` mapping). All references are side-safe (`LogType` enum + pure helpers).
2. `Client/Tests/FilterTests.lua` — live-level tests using the real `Client.GetLogLevel()`:
   ```lua
   Collider.describe("ClogsBridge live client filter", function()
       Collider.it("ResolveDefaultMinType matches the live client log level", function()
           local live_level = Client.GetLogLevel()
           local expected = ClogsBridge.LogTypeFromLevel(live_level)
           Collider.expect(ClogsBridge.ResolveDefaultMinType()).to.equal(expected)
       end)

       Collider.it("default filter forwards only console-visible types", function()
           local settings = ClogsBridge.GetSettings()
           settings.MinLogType = nil
           settings.LogTypes = nil
           local resolved = ClogsBridge.ResolveDefaultMinType()
           -- Error (severity 9) is above any resolvable min -> always forwarded.
           Collider.expect(ClogsBridge.ShouldForward(LogType.Error, settings, resolved)).to.equal(true)
           -- Below-min assertion computed from live resolution (robust for any client log level).
           Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, settings, resolved))
               .to.equal(ClogsBridge.LogTypeSeverity("Verbose") >= ClogsBridge.LogTypeSeverity(resolved))
       end)
   end)
   ```
**Verification**: client suite via Step 5; server side: `collider ptest clogs-bridge` green (shared file also runs server-side).

### Step 3: `Client/Tests/CaptureTests.lua`
**Goal**: Prove capture → filter → forward with a `Events.CallRemote` test double (I2).
**Files**: `Client/Tests/CaptureTests.lua` (new)
**Actions**:
1. Test double helper — patch `Events.CallRemote`, restore in all paths (A5). Assert by **unique markers**, never by exact capture counts (A8):
   ```lua
   Collider.describe("ClogsBridge client capture", function()
       local function WithCapturedCallRemote(fn)
           local captured = {}
           local original = Events.CallRemote
           Events.CallRemote = function(...)
               table.insert(captured, { n = select("#", ...), ... })
           end
           local ok, err = pcall(fn, captured)
           Events.CallRemote = original
           if not ok then error(err, 2) end
           return captured
       end

       local function FindCaptured(captured, marker)
           for _, call in ipairs(captured) do
               if call[1] == "ClogsBridge:SubmitLog" and type(call[3]) == "table"
                   and tostring(call[3].Text):find(marker, 1, true) then
                   return call[3]
               end
           end
           return nil
       end
   ```
2. Test: `Console.Log`/`Console.Error` round-trip through capture:
   ```lua
       Collider.it("forwards a Console.Log as a SubmitLog entry", function()
           local captured = WithCapturedCallRemote(function(cap)
               Console.Log("CLOGS_CAPTURE_MARKER_A")
               Collider.Async.WaitUntil(function()
                   return FindCaptured(cap, "CLOGS_CAPTURE_MARKER_A") ~= nil
               end, 2000)
           end)
           local entry = FindCaptured(captured, "CLOGS_CAPTURE_MARKER_A")
           Collider.expect(entry).to.exist()              -- wait must have succeeded
           Collider.expect(entry.Type).to.equal("Scripting")  -- A4: Console.Log -> LogType.Scripting
           Collider.expect(entry.Count).to.equal(1)
           Collider.expect(type(entry.ClientTime)).to.equal("number")
       end)
   ```
   Same pattern for `Console.Error("CLOGS_CAPTURE_MARKER_B")` asserting `entry.Type == "ScriptingError"` (A4).
3. Test: filtering gate — `ClogsBridge.SetSetting("MinLogType", "Error")`, emit a Display-type log + an Error-type log, assert only the Error marker is forwarded; restore `MinLogType` to nil afterwards (settings are shared state — always restore in the test).
4. Test: `Enabled=false` blocks forwarding (captured stays empty for a marker emitted while disabled).
**Verification**: client test files run under collider (Step 5) and under collider's own external run (`ClientEnumerationTests.lua` — must stay at 0 errors, I2 note).

### Step 4: `Client/Tests/ReentrancyTests.lua`
**Goal**: Bridge-originated console output is NOT re-captured (guard works).
**Files**: `Client/Tests/ReentrancyTests.lua` (new)
**Actions**:
1. Use the real guarded path: `ClogsBridge.StartCapture()` called a second time emits `BridgeWarn("clogs: capture already started; ...")` with the guard held for 100 ms (plan 008 fix).
2. Deterministic ordering assertion — the guarded warning must never appear **before** a post-guard canary:
   ```lua
   Collider.describe("ClogsBridge re-entrancy guard", function()
       Collider.it("does not capture the bridge's own warning output", function()
           local captured = WithCapturedCallRemote(function(cap)
               ClogsBridge.StartCapture()  -- duplicate -> BridgeWarn (guarded)
               -- Wait until the guard clears (BridgeWarn holds it for 100 ms).
               Collider.Async.WaitUntil(function() return not ClogsBridge.IsCapturing() end, 2000)
               -- Canary emitted AFTER the guard cleared; LogEntry fires next tick (A4).
               Console.Log("CLOGS_REENTRANCY_CANARY")
               Collider.Async.WaitUntil(function()
                   return FindCaptured(cap, "CLOGS_REENTRANCY_CANARY") ~= nil
               end, 2000)
           end)
           -- The guarded warning (if leaked) would have been captured before the canary.
           Collider.expect(FindCaptured(captured, "capture already started")).to_not.exist()
           Collider.expect(FindCaptured(captured, "CLOGS_REENTRANCY_CANARY")).to.exist()
       end)
   end)
   ```
   (Reuse `WithCapturedCallRemote`/`FindCaptured` — either duplicate locally or extract into `Client/Tests/TestHelpers.lua` shared by CaptureTests/ReentrancyTests.)
3. Add a second test: with `ClogsBridge.SetCapturing(true)` and a short timer clearing it (mirroring `BridgeWarn`), a `Console.Log` emitted while capturing is not forwarded; restore guard state after.
**Verification**: client suite green (Step 5); no `capture already started` text ever lands in the session file during E2E (Step 6).

### Step 5: Run the client test suite via collider
**Goal**: Execute all client tests on a real client.
**Files**: none
**Actions**:
1. `runner.py server start`, `runner.py client start`, `runner.py signals wait --client-connected`.
2. `runner.py server exec "package reload all"` (A9 — pushes the new `Client/Tests/` + `Shared/Tests/` files).
3. Full package run (server + client dispatch): `runner.py server exec "collider ptest clogs-bridge"` → expect shared+server+client stats with 0 client errors.
4. Targeted client-only run: `runner.py server exec "client_lua_run \"Collider.RunClientPTest('clogs-bridge')\""` → read the summary in the server log.
5. Confirm collider's own suite still passes with our new files: `runner.py server exec "collider ptest collider"` (ClientEnumerationTests external run must report 0 errors — I2).
**Verification**: summaries report `Client: X/X/0` with all new tests passing.

### Step 6: End-to-End hardening verification (manual, via middleware)
**Goal**: Prove every task §2/§3 acceptance criterion against a real server + client.
**Files**: none (verification only)
**Actions** (all commands via `runner.py`):
1. **Round-trip + identity**: with one client connected, `server exec "client_lua_run Console.Error('CLOGS_E2E_ERROR_MARKER')"`; then on the server read `clogs/<session>/<steamid>_<id>_<name>.log` — the stored line must contain the marker, the correct player `ID`, `SteamID`, and `Name` (identity is server-derived, `Server/Index.lua:18`). Verify the line also appeared in the server console (`PrintToConsole`).
2. **stop/start**: `server exec "clogs stop"` → emit another marker → file unchanged; `server exec "clogs start"` → marker lands. (Applies to pre-buffering immediate mode; with 006 implemented the flush interval adds ≤250 ms latency.)
3. **MinLogType command**: `server exec "clogs set MinLogType Error"` → `Console.Log` marker dropped, `Console.Error` marker kept; reset to `Display`/nil.
4. **Reload/session**: `server exec "package reload all"` → `clogs status` shows a NEW session id; a new marker lands in the new session folder; old folder's files are closed (readable, non-zero, last line flushed).
5. **No feedback loop (sustained logging)**: `client_lua_run` a loop of 50 `Console.Log("CLOGS_FLOOP")`; assert the session file gains exactly 50 lines (or, with 006 stacking enabled, a `(xN)` grouped count — no runaway growth); the server's `PrintLog` output must never re-enter (server never subscribes `LogEntry`, `.agents/NAT/rules.md` §2).
6. **Stale/cross-session events**: disconnect the client mid-stream (`client stop`), then re-join; emit logs; `clogs status` + file listing — no nil crashes in server log, no zero-byte files, prior handles closed (`ls -la clogs/*/`).
7. **[006/007]** Buffering: with 3 rapid identical `Console.Log` markers, the stored line shows `(x3)` (stacking) — or 3 separate lines with `BufferEnabled=false`. Rate limiting: with 007 implemented, flood 500 logs and confirm a single throttled warning line (`Rate limit exceeded for ...`) and no crash.
**Verification**: every criterion above ticks green; server log free of `nil`/traceback errors.

### Step 7: Regression + wrap-up
**Goal**: Full suite green; docs not claiming "client tests unsupported" anymore.
**Files**: none
**Actions**:
1. `collider ptest clogs-bridge` (server+client) and `collider ptest collider` — all green.
2. `clogs status` sanity after all the E2E toggles.
3. Note in the plan if any criterion needed a middleware fix (like plan 008's `--client-ready` fix).
**Verification**: suites green; no leftover state (settings reset to defaults by test cleanup).

## File Changes Summary

### New Files
- `Client/Tests/CaptureTests.lua` — CallRemote-patch capture/forward/filter tests
- `Client/Tests/ReentrancyTests.lua` — re-entrancy guard tests
- `Client/Tests/FilterTests.lua` — live `ResolveDefaultMinType` client-level tests
- `Client/Tests/TestHelpers.lua` — `WithCapturedCallRemote` / `FindCaptured` shared by the client tests
- `Shared/Tests/FilterTests.lua` — pure filter logic tests (moved content)

### Modified Files
- `Server/Tests/*.lua` — moved from `Tests/Server/` (git mv, content unchanged)
- `Shared/Collider.lua` — manifest: `Server = { "Server/Tests/*.lua" }`, `Client = { "Client/Tests/*.lua" }`, `Shared = { "Shared/Tests/*.lua" }`
- `Client/Tests/ExternalFixtureTests.lua` — **unchanged** (kept for collider's own tests, I4)

### Deleted Files
- `Tests/Server/*.lua` (moved), `Tests/` folder

## Testing Strategy

### Unit Tests
- `Shared/Tests/FilterTests.lua` (pure, both sides), `Client/Tests/FilterTests.lua` (live level)
- `Client/Tests/CaptureTests.lua` (filter gates, forwarding shape, disabled state)
- `Client/Tests/ReentrancyTests.lua` (guard holds, canary ordering)

### Integration Tests
- `collider ptest clogs-bridge` (server + client dispatch) and `collider ptest collider` (external run must stay clean)
- Direct `Collider.RunClientPTest('clogs-bridge')` via `client_lua_run`

### Manual Testing
- Step 6 E2E checklist: round-trip, identity, stop/start, MinLogType, reload session, no-feedback-loop, stale events, file handle closure

## Risk Assessment

### Technical Risks
- [Collider runner's own Console.Log lines are captured by the live bridge during client tests]: mitigated by unique-marker assertions, never exact counts (A8).
- [Patching `Events.CallRemote` leaks to later tests if an assertion fails]: `pcall` + always-restore in `WithCapturedCallRemote` (A5).
- [Live client log level varies (1/2/3) → brittle expectations]: below-min assertions are computed from the live resolved type (Step 2).
- [Shared tests reference client-only globals (`Client`) → server-side errors]: live-level tests live only in `Client/Tests/` (I1); shared folder holds pure logic only.
- [E2E requires tasks 006/007]: marked checklist items are skipped gracefully if not yet implemented; re-run 005 E2E after 006/007 land.
- [New client test files break collider's external enumeration run]: tests are side-safe, pass standalone (Step 5.5).

### Dependencies
- Collider (installed, client execution supported — A1)
- Tasks 006/007 (for full-pipeline E2E items)
- `nanos-middleware` + `agent-tools` packages for live runs

## Estimated Time
- **Estimated Time**: 4–6 hours (migration 0.5h, filter tests 0.5h, capture tests 1–1.5h, reentrancy 0.5–1h, client run 0.5h, E2E 1–1.5h, regression 0.25h)

## Implementation Notes & Deviations (2026-08-15, code-task)

1. **Client tests are synchronous by design** (deviation from the plan's WaitUntil-based sketches): `Async.WaitUntil` only re-checks its condition when its own timeout timer fires and returns `false` once that timer elapsed even if the condition became true at that moment; worse, stale 50 ms poll timers poking `Async.PendingThread` after a nested session thread died raised `cannot resume dead coroutine` errors and stalled collider's outer session (`collider ptest collider` client phase timed out). All `Client/Tests/*.lua` tests drive `HandleLogEntry`/`BufferLog` synchronously; the two timer-dependent buffer behaviors (interval idempotency, stop-flush drain) are asserted behaviorally. The engine-time paths (LogEntry next-tick delivery, flush interval, stacking) are verified in the Step 6 E2E instead.
2. **E2E found a real guard leak → fixed in `Client/Capture.lua`**: `BridgeWarn`'s 100 ms timer guard could expire before the warning's `LogEntry` was delivered under client load (the "capture already started" warning leaked into the server session file). `HandleLogEntry` now releases the guard by text match when the awaited message arrives, with a 2 s backstop timer; delayed delivery is dropped by message matching even after the guard released.
3. **Step 6 E2E checklist results** (all green): round-trip + identity (correct ID/SteamID/Name), stop/start pause+resume, `MinLogType Error` filtering, reload → new session with old files intact (non-zero, closed), no feedback loop (50-log loop stays at 51 lines, no growth), client disconnect/rejoin → no nil crashes, no zero-byte files (new per-player file for the new ID), stacking `(x3)` on 3 identical rapid logs, rate-limit flood → single warning (`402 logs dropped this second`).
4. **`Shared/Collider.lua`** gains `ClientTestTimeout = 60000` (defensive; the suite is fast).
5. **collider's own suite with a client connected**: `collider ptest collider` now completes (122 passes, 0 errors — Server 60, Client 62) once the clogs-bridge client tests stopped yielding; `ClientEnumerationTests` external run of `clogs-bridge/Client/Tests` reports 0 errors.

## Next Steps
- [x] Answer questions above (all answered by user)
- [x] Review and approve the plan
- [x] Begin implementation via `code-task` (after tasks 006/007)
