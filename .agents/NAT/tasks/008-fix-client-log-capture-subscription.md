# Task 008: Fix Client Log Capture Subscription

## Title
Fix Client Log Capture Subscription (`Console.Subscribe` vs `Events.Subscribe`)

## Objective
The client-side log capture never fires because `ClogsBridge.StartCapture()` subscribes to the `LogEntry` event via `Events.Subscribe`, but `LogEntry` is a **`Console` static-class event** (authority `both`, see `official/api/StaticClasses/Console.json`). `Events.Subscribe` only listens for local custom events triggered by `Events.Call()`, so no log is ever captured — every `clogs/` session directory on disk is empty. Fix the subscription so client `Console.Log`/warnings/errors are actually captured and forwarded to the server.

## Functional Specifications

- In `Client/Capture.lua`, `ClogsBridge.StartCapture()` currently calls:
  ```lua
  Events.Subscribe("LogEntry", ClogsBridge.HandleLogEntry)
  ```
  It must subscribe to the engine event on the correct static class:
  ```lua
  Console.Subscribe("LogEntry", ClogsBridge.HandleLogEntry)
  ```
- Preserve the existing re-entrancy guard (`is_capturing`) and the idempotent single-subscription guard (`is_subscribed`): bridge-originated `Console.*` output must not be re-captured (no infinite loop), and a duplicate `StartCapture()` must warn and no-op.
- No server-side change is expected: `HandleRemoteLog` already validates the entry, formats it, and stores it per-client (`GetLogFilePath` keys on `SteamID` + `Name`). Confirm the full path works end-to-end once capture actually fires.
- Verify the `LogEntry` event fires for **Lua** `Console.Log`/`Console.Warn`/`Console.Error` calls (not only engine-internal logs), and for `LogType` values the bridge maps in `Shared/LogType.lua`.

## Acceptance Criteria

- [ ] `ClogsBridge.StartCapture()` subscribes via `Console.Subscribe("LogEntry", ...)`.
- [ ] After the fix, a `Console.Log("hello")` executed on a connected client appears in the server's `clogs/<session>/<steamid>_<name>.log` file (session directory no longer empty).
- [ ] Client log capture works for **multiple concurrent clients**, each writing to its own per-client file.
- [ ] Re-entrancy guard prevents the bridge's own log output from being re-captured (no infinite forwarding loop).
- [ ] `StartCapture()` remains idempotent (second call warns and does not double-subscribe).
- [ ] `ShouldForward` filtering (min type / explicit `LogTypes`) is respected after the fix.
- [ ] Existing clogs-bridge unit tests still pass (server-side `RemoteHandlerTests`, `StorageTests`, etc.), and a new/updated client test (see task 005) asserts capture actually fires.

## Guidance

### File Location
- `Packages/clogs-bridge/Client/Capture.lua` — the only file expected to change (the `StartCapture` subscription).
- `Packages/clogs-bridge/Client/Index.lua` — calls `ClogsBridge.StartCapture()`; no change expected.

### Verification Approach (live)
1. Start the server and spawn a client (`runner.py client start`, wait `signals wait --client-connected`).
2. Trigger a client log: `runner.py server exec "client_lua_run Console.Log('clogs capture smoke test')"`.
3. Confirm the server-side file appears under `clogs/<session>/` (check `ls clogs/*/`), or the console shows it when `PrintToConsole` is enabled (`runner.py server exec "clogs status"`).

### Rules to Observe
- This is a `[verified 2026-08-14 · Nanos 1.151.2]` engine fact: class events use `<Class>.Subscribe`, custom events use `Events.Subscribe` (see `nanos-docs-ai/verified_engine_behaviors.md` §3).
- Do **not** localize top-level globals (`Console`, `Events` used directly). Follow package rules in `Packages/clogs-bridge/docs/rules.md`.

## Questions for the Implementer
1. Does `Console.Subscribe("LogEntry", ...)` fire for Lua `Console.Log` calls, or only for engine-internal log output? (Verify with a live probe before assuming.)
2. Does the `LogEntry` subscription survive `package reload all`, or must `StartCapture` be re-invoked on the client after a reload?
3. Two players with the same SteamID and name would collide on the same output file — is per-session file separation (or appending) sufficient for the intended multi-client use, or should the file path include a session/player id token?
4. Should the capture also forward the engine's own startup/connection log lines (which may flood the bridge at log level 2/3), or should filtering be tightened first?
