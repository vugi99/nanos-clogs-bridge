# Task 010: Regression Tests for Storage Guarded-Open and Re-entrancy Guard

## Title
Regression Tests for Storage Guarded-Open and Re-entrancy Guard

## Objective
Two session-report findings are currently unguarded by tests: (1) the server's `OpenAppend` hardening (pcall-guarded `File` open tolerating a missing session folder) has no regression coverage, and (2) the client's message-level re-entrancy guard (text-match release of the guard when the awaited bridge warning arrives) is only partially covered. Add dedicated, deterministic regression tests for both so a future refactor cannot silently reintroduce the `File` constructor raise or the self-capture feedback loop.

## Background

- `Server/Storage.lua` `OpenAppend(path)` wraps `File(path, false)` in `pcall` because the `File` constructor **raises** (it does not return a bad handle) when the parent directory does not exist. A live client forwarding logs while the tests removed the session folder triggered this (`StorageTests` failed intermittently). The existing `file:IsGood()` tolerance was defeated because the constructor raises before `IsGood` can be checked.
- `Client/Capture.lua` `BridgeWarn` sets `is_capturing = true` and `pending_message = <text>`, then relies on `HandleLogEntry` to release the guard when the awaited message arrives (substring match). This is only lightly exercised by `Client/Tests/ReentrancyTests.lua`; the message-level release path (the awaited warning arriving later, and the 2s backstop) is not asserted.
- Both behaviors are documented in the plan 006/007/005 implementation notes; this task makes them regression-proof.

## Functional Specifications

### 1. Storage guarded-open regression tests
In `Server/Tests/StorageTests.lua`, add cases that (without a live client) prove the missing-session-folder path does not raise:
- **Missing session dir for sync write**: point `BaseDirectory` at a temp dir, call `StoreLog` in `sync` mode, delete the session folder (simulate the removed `clogs/` folder), then call `StoreLog` again — assert no error is raised and a single throttled `Console.Warn` (or captured warn) is emitted rather than a crash.
- **Missing session dir for async flush**: enqueue writes via `StoreLog` in `async` mode, delete the session folder, then call `FlushWriteQueue()` — assert no error is raised and the warn path fires.
- Use the existing `CleanupTempBase`/`SetupTempBase` helpers and the `CaptureWarns`-style pattern already used in `RateLimitTests.lua` to assert the warn is emitted (and no `error` propagates).
- Do **not** assert exact warn counts or exact file counts (per `AGENTS.md` "Do Not Write Fragile Tests").

### 2. Client message-level re-entrancy guard regression tests
In `Client/Tests/ReentrancyTests.lua`, add cases that exercise the message-level release path directly and deterministically (synchronous, like the existing tests):
- **Guard releases on the awaited message**: hold the guard via a duplicate `StartCapture` (which calls `BridgeWarn("clogs: capture already started; ...")`), then deliver `HandleLogEntry` with the **same** message text (mimicking the delayed LogEntry) and assert `ClogsBridge.IsCapturing()` becomes `false`.
- **Guard does NOT release on an unrelated message**: while the guard is held, deliver a different message and assert the guard stays held.
- **Text-match survives guard expiry**: set `pending_message` via `BridgeWarn`-like path, then (optionally via a test seam) assert that a delayed matching `HandleLogEntry` is still dropped even after the guard was force-cleared — mirroring the `pending_message` backstop in `HandleLogEntry`.
- Reuse `TestHelpers.lua` (`WithCapturedCallRemote`, `FindCaptured`) so the assertions are behavioral (membership), not timing-based.

## Acceptance Criteria

- [ ] `StorageTests` includes a missing-session-folder case for both `sync` and `async` store modes that completes without raising.
- [ ] The guarded-open warn path is asserted (a warn is emitted, no crash) using the `CaptureWarns` pattern.
- [ ] `ReentrancyTests` asserts the message-level guard release on the awaited message, and non-release on an unrelated message.
- [ ] `ReentrancyTests` asserts the delayed matching entry is dropped (no `CallRemote` to `ClogsBridge:SubmitLog`) even when the guard was force-cleared.
- [ ] All tests are deterministic and synchronous (no `Async.WaitUntil`, no engine timers, no timing assertions).
- [ ] `collider ptest clogs-bridge` is green on both server and client sides.
- [ ] No fragile exact-count or exact-file-list assertions added.
- [ ] Console logs follow `Packages/clogs-bridge/docs/rules.md` (no `[ClogsBridge]` prefix).

## Guidance

### File Locations
- `Packages/clogs-bridge/Server/Tests/StorageTests.lua` — guarded-open regression cases.
- `Packages/clogs-bridge/Client/Tests/ReentrancyTests.lua` — message-level guard cases.
- `Packages/clogs-bridge/Client/Tests/TestHelpers.lua` — reuse existing capture helpers.

### Code Pattern (storage warn capture)
```lua
local function CaptureWarns(fn)
    local lines = {}
    local saved = Console.Warn
    Console.Warn = function(msg) table.insert(lines, tostring(msg)) end
    local ok, err = pcall(fn)
    Console.Warn = saved
    if not ok then error(err, 2) end
    return lines
end
```

### Testing Approach
- Run `collider ptest clogs-bridge` (server + client). The new cases must pass with and without a connected client (no live-interleaving dependence).
- Keep every new assertion behavioral (membership/match), never exact counts, per `AGENTS.md`.

## Questions for the Implementer

1. How should the "deleted session folder" be simulated safely inside a test without disturbing live clients? Recommend: set `BaseDirectory` to a fresh temp dir (`clogs-temp-<suffix>`), init a session, then `pcall(File.Remove, dir)` on the temp folder only (never the real `clogs/` folder), and restore via `CleanupTempBase`-style teardown.
A: Cleanup after running.
2. Is a test seam needed to inject the message-level guard release (rather than relying on a real async LogEntry)? Recommend: drive `HandleLogEntry` directly with a crafted text string — no new seams needed, matching the existing synchronous style.
A: Recommendation
3. Should the storage warn assertion count warnings, or just assert "at least one warn was emitted"? Recommend: assert membership/occurrence, not an exact count.
A: Recommendation