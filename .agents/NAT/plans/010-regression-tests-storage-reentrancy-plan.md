# Implementation Plan: Regression Tests for Storage Guarded-Open and Re-entrancy Guard

## Task Reference
- **Task File**: `.agents/NAT/tasks/010-regression-tests-storage-reentrancy.md`
- **Task Number**: 010
- **Priority**: Medium

## Engine Assumption Register

| # | Assumption | Status | Evidence |
| :--- | :--- | :--- | :--- |
| A1 | The `File` constructor **raises** (does not return a bad handle) when the parent directory does not exist — the exact behavior being regression-guarded | **VERIFIED** | Existing `Server/Storage.lua:96-102` (`OpenAppend` pcall); task background (session report finding); the new tests assert the guard does not raise |
| A2 | `File.Remove` removes empty directories | **VERIFIED** | Existing `Server/Tests/StorageTests.lua:28-35` `CleanupTempBase` removes temp dirs via `pcall(File.Remove, dir_path)` |
| A3 | `File.Remove` on a **non-empty** directory may fail or raise (no recursion guarantee) | **UNVERIFIED** | Test design deliberately avoids reliance: delete inner file(s) first, then the directory (see Step 1) |
| A4 | `Console.Warn` can be patched as a test double on the server and restored in all paths (pcall) | **VERIFIED** | `Server/Tests/RateLimitTests.lua:27-35` `CaptureWarns`; collider `CaptureOutput` pattern (plan 005 A5) |
| A5 | Client `LogEntry` delivery is asynchronous — **not needed here**: task 010 drives `ClogsBridge.HandleLogEntry` synchronously (existing ReentrancyTests style), so no timing assumptions | **VERIFIED-SAFE** | Plan 008 spike + existing `Client/Tests/ReentrancyTests.lua` |

## Questions and Recommendations

### Blocking Questions
*(none — all task questions answered in the ticket)*

### Important Questions (resolved by user)

**I1 — How is the "deleted session folder" simulated safely?** (task Q1)
- *Answer*: **Cleanup after running.** `BaseDirectory` is pointed at the `clogs-temp` temp dir (`SetupTempBase`), the session folder inside it is removed with `pcall(File.Remove, ...)` — never the real `clogs/` folder — and `CleanupTempBase` restores a fresh real session and removes the temp dir afterwards.
- *Decision*: In `sync` mode the session folder contains the file written by the first `StoreLog`, so delete that file **first**, then the folder (A3). In `async` mode nothing has been flushed yet, so the folder is empty and `File.Remove` on it directly is safe (A2).

**I2 — Is a test seam needed for the message-level guard release?** (task Q2)
- *Answer*: **No new seams.** Drive `ClogsBridge.HandleLogEntry` directly with the literal `BridgeWarn` message text (`StartCapture` duplicate → `"clogs: capture already started; ignoring duplicate StartCapture."`), matching the existing synchronous ReentrancyTests style.
- *Note*: `pending_message` is a module-local in `Client/Capture.lua` (not readable from tests); the awaited text is a fixed string in `StartCapture` (`Client/Capture.lua:98`), so the literal is stable and behavioral.

**I3 — Warn assertion: count vs occurrence?** (task Q3)
- *Answer*: **Membership/occurrence only.** A helper finds a captured warn line matching `"failed to open"`; never assert `#lines == N` (exact counts are fragile — AGENTS.md "Do Not Write Fragile Tests").

### Nice-to-have Questions (assumptions)

**N1 — Storage regression-case placement.** New cases go in the existing `Server/Tests/StorageTests.lua` describe block (no new file); the `CaptureWarns` helper is duplicated locally (RateLimitTests has its own copy — consistent with the existing "no shared test util" layout).

## Prerequisites
- [ ] Tasks 005/006/007 implemented (existing test infrastructure: `TestHelpers.lua`, `CaptureWarns` pattern, synchronous client tests)
- [ ] `collider` + `agent-tools` in `Config.toml [game].packages`
- [ ] Collider baseline: record `collider ptest clogs-bridge` pass count before edits

## Implementation Steps

### Step 1: Storage guarded-open regression cases in `Server/Tests/StorageTests.lua`
**Goal**: Prove the missing-session-folder path never raises, for both store modes, with a captured warn.
**Files**: `Server/Tests/StorageTests.lua`
**Actions**:
1. Add the `CaptureWarns` local helper (mirror `RateLimitTests.lua:27-35`) plus a membership matcher:
   ```lua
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

   ---Returns the first captured line containing pattern (membership assertion).
   ---@param lines string[]
   ---@param pattern string Plain-text substring
   ---@return string|nil line
   local function FindLine(lines, pattern)
       for _, line in ipairs(lines) do
           if line:find(pattern, 1, true) then return line end
       end
       return nil
   end
   ```
2. **Sync-mode case** — write once, remove the session folder, write again inside `CaptureWarns`:
   ```lua
   Collider.it("sync StoreLog tolerates a removed session folder", function()
       SetupTempBase()
       ClogsBridge.SetSetting("StoreMode", "sync")
       local identity = { ID = 1, SteamID = "s3", Name = "n" }
       ClogsBridge.StoreLog(identity, { Text = "pre", Type = "Display", ClientTime = 1, Count = 1 })

       -- Simulate the removed clogs/ folder: delete the written file, then the
       -- (now empty) session folder. Never touches the real clogs/ folder.
       local session_dir = string.format("clogs-temp/%s", ClogsBridge.GetSessionId())
       pcall(File.Remove, ClogsBridge.GetLogFilePath(identity))
       pcall(File.Remove, session_dir)

       local lines = CaptureWarns(function()
           ClogsBridge.StoreLog(identity, { Text = "post", Type = "Display", ClientTime = 2, Count = 1 })
       end)
       -- Occurrence, not exact count: the guarded-open path warns instead of crashing.
       Collider.expect(FindLine(lines, "failed to open")).to.exist()
       CleanupTempBase()
   end)
   ```
3. **Async-mode case** — enqueue, remove the (empty) session folder, flush inside `CaptureWarns`:
   ```lua
   Collider.it("async flush tolerates a removed session folder", function()
       SetupTempBase()
       ClogsBridge.SetSetting("StoreMode", "async")
       local identity = { ID = 1, SteamID = "s4", Name = "n" }
       ClogsBridge.StoreLog(identity, { Text = "queued", Type = "Display", ClientTime = 1, Count = 1 })

       -- Nothing flushed yet, so the session folder is empty and removable (A2).
       pcall(File.Remove, string.format("clogs-temp/%s", ClogsBridge.GetSessionId()))

       local lines = CaptureWarns(function()
           ClogsBridge.FlushWriteQueue()
       end)
       Collider.expect(FindLine(lines, "failed to open")).to.exist()
       CleanupTempBase()
   end)
   ```
   - No exact warn counts, no exact file counts (AGENTS.md). `CleanupTempBase` already tolerates already-removed paths (pcall guards, `StorageTests.lua:25-35`).
   - Live-client safety: `clogs-temp` redirects all writes; any live forwarded entry lands in the temp session and is dropped with a warn (no crash) when the folder is gone — never touches the real `clogs/` folder.
**Verification**: `collider ptest clogs-bridge` server suite green, with and without a connected client.

### Step 2: Client message-level re-entrancy guard cases in `Client/Tests/ReentrancyTests.lua`
**Goal**: Deterministic coverage of the `pending_message` release path in `HandleLogEntry`.
**Files**: `Client/Tests/ReentrancyTests.lua`
**Actions**: Add three synchronous cases (same style as the existing two — direct `HandleLogEntry` drive, `WithCapturedCallRemote`/`FindCaptured` from `TestHelpers.lua`):
1. **Guard releases on the awaited message** — duplicate `StartCapture` holds the guard with `pending_message = "clogs: capture already started; ignoring duplicate StartCapture."`; delivering the same text releases it:
   ```lua
   Collider.it("guard releases exactly when the awaited message arrives", function()
       ClogsBridge.StartCapture()                      -- duplicate -> BridgeWarn (guard held)
       Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
       local captured = Helpers.WithCapturedCallRemote(function(cap)
           ClogsBridge.HandleLogEntry(
               "clogs: capture already started; ignoring duplicate StartCapture.",
               LogType.ScriptingWarn)
       end)
       Collider.expect(ClogsBridge.IsCapturing()).to.equal(false)
       -- The awaited warning itself must not be forwarded.
       Collider.expect(Helpers.FindCaptured(captured, "capture already started")).to_not.exist()
       ClogsBridge.SetCapturing(false)                  -- restore guard state
   end)
   ```
2. **Guard does NOT release on an unrelated message** — while held, an unrelated entry keeps the guard up and is dropped:
   ```lua
   Collider.it("guard stays held on an unrelated message", function()
       ClogsBridge.StartCapture()
       Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
       local captured = Helpers.WithCapturedCallRemote(function(cap)
           ClogsBridge.HandleLogEntry("CLOGS_UNRELATED_WHILE_GUARDED", LogType.Scripting)
           ClogsBridge.FlushBuffer()
       end)
       Collider.expect(ClogsBridge.IsCapturing()).to.equal(true)
       Collider.expect(Helpers.FindCaptured(captured, "CLOGS_UNRELATED_WHILE_GUARDED")).to_not.exist()
       ClogsBridge.SetCapturing(false)
       ClogsBridge.HandleLogEntry(
           "clogs: capture already started; ignoring duplicate StartCapture.",
           LogType.ScriptingWarn)                        -- clear pending_message (cleanup)
   end)
   ```
3. **Delayed matching entry dropped after force-clear** — `pending_message` backstop survives the guard window:
   ```lua
   Collider.it("delayed matching entry is dropped after the guard was force-cleared", function()
       ClogsBridge.StartCapture()                        -- sets pending_message, guard held
       ClogsBridge.SetCapturing(false)                   -- force-clear: guard released, pending_message remains
       local captured = Helpers.WithCapturedCallRemote(function(cap)
           ClogsBridge.HandleLogEntry(
               "clogs: capture already started; ignoring duplicate StartCapture.",
               LogType.ScriptingWarn)
           ClogsBridge.FlushBuffer()
       end)
       -- Dropped by text match (no SubmitLog), and pending_message consumed.
       Collider.expect(Helpers.FindCaptured(captured, "capture already started")).to_not.exist()
       ClogsBridge.SetCapturing(false)
   end)
   ```
   - Notes: the 2 s guard backstop timer scheduled by `BridgeWarn` is idempotent — it may fire later between tests and re-clear already-cleared state; no test asserts across a tick, so no flakiness (A5). All assertions are membership-based, never timing-based or exact-count.
**Verification**: `collider ptest clogs-bridge` client suite green; `collider ptest collider` external enumeration of `clogs-bridge/Client/Tests` stays at 0 errors.

### Step 3: Full regression run
**Goal**: Suites green on both sides, with and without a connected client.
**Files**: none
**Actions**:
1. `runner.py server start`, `runner.py client start`, `runner.py signals wait --client-ready`; `server exec "package reload all"` (pushes the edited test files to the client).
2. `server exec "collider ptest clogs-bridge"` → server + client suites green (record pass counts; must equal baseline + new cases).
3. `server exec "collider ptest collider"` → ClientEnumerationTests external run reports 0 errors (new ReentrancyTests cases are synchronous and side-safe).
4. Repeat the server suite **without** a client connected (`client stop`, then `collider ptest clogs-bridge`) — the new storage cases must pass identically (no live-interleaving dependence).
**Verification**: all suites green in both client states; server log free of `nil`/traceback errors.

## File Changes Summary

### New Files
*(none — all changes are additive cases in existing test files)*

### Modified Files
- `Server/Tests/StorageTests.lua` — `CaptureWarns` + `FindLine` helpers; sync-mode and async-mode missing-session-folder cases
- `Client/Tests/ReentrancyTests.lua` — awaited-message release, unrelated-message non-release, delayed-drop-after-force-clear cases

## Testing Strategy

### Unit Tests
- `Server/Tests/StorageTests.lua`: guarded-open warns (no raise) for `sync` and `async` store modes with a deleted session folder
- `Client/Tests/ReentrancyTests.lua`: message-level release on awaited text; no release on unrelated text; delayed matching entry dropped after force-clear

### Integration Tests
- `collider ptest clogs-bridge` (server + client), with and without a live client
- `collider ptest collider` — external client enumeration clean

### Manual Testing
- None required beyond the collider runs (all assertions are synchronous and deterministic; live-interleaving independence proven by the no-client run)

## Risk Assessment

### Technical Risks
- [`File.Remove` on a non-empty directory (A3)]: avoided by deleting the inner log file before the session folder in the sync case; the async case deletes an empty folder
- [Live client forwards entries into the removed temp session during the test]: single-threaded — remote handlers cannot interleave inside the synchronous `CaptureWarns` block; between blocks the tolerant path warns and drops, no crash; real `clogs/` folder never touched
- [Guard backstop timer fires between client tests]: idempotent (re-clears already-cleared state); tests assert only within their synchronous block
- [Fragile exact-count assertions]: banned — warn assertion is membership (`FindLine`), never `#lines == N`

### Dependencies
- Tasks 005 (client test layout), 006/007 (existing `TestHelpers`/`CaptureWarns` patterns)
- `nanos-middleware` + `agent-tools` for the live runs

## Estimated Time
- **Estimated Time**: 2–3 hours (storage cases 0.75h, reentrancy cases 0.75h, dual-state regression runs 0.5–1h, fixes 0.25h)

## Next Steps
- [x] Answer questions above (I1: temp-dir + cleanup; I2: direct drive, no seams; I3: membership assertions)
- [x] Approve implementation plan
- [x] Begin implementation via `code-task`

## Implementation Notes (2026-08-15)

- All three re-entrancy cases and both storage cases pass as written. The sync-mode case removes the written file before the session folder (A3: no non-empty dir removal); the async case removes the empty folder.
- Full-suite results: 100 passes / 0 errors with 1 client (Server 64, Client 36 — 2 new storage + 3 new reentrancy cases); 64 passes / 0 errors with no client (identical server suite, proving no live-interleaving dependence). `collider ptest collider` stays at 0 errors.
