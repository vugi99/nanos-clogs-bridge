# Task 005: Client-Side Tests & End-to-End Hardening

## Title
Client-Side Tests & End-to-End Hardening

## Objective
Add the client-side test coverage for the capture/forwarding path (the "last task" from the Idea, once collider supports client execution) and harden the full pipeline end-to-end: verify a real client log round-trips to the server, is printed, and is stored in the correct session file with correct identity — plus cross-session/package-reload safety.

## Functional Specifications

### 1. Client-Side Tests (collider)
Add client tests that run on an actual client once collider supports client-side test execution:

- `Tests/Client/CaptureTests.lua`: subscribe to `LogEntry`, trigger a synthetic `Console.Log`/`Console.Error`, and assert the captured entry is filtered and forwarded (observe via a test double that intercepts `Events.CallRemote`, or by asserting server receipt through collider's remote-event test helpers).
- `Tests/Client/ReentrancyTests.lua`: verify that bridge-originated console output is NOT re-captured (guard works).
- `Tests/Shared/FilterTests.lua` (extended): confirm `ResolveDefaultMinType` maps the live `Client.GetLogLevel()` value and that the default filter forwards only console-visible types.

### 2. End-to-End Verification
Using `nanos-middleware` with a real server + client:
1. Start the server, ensure `clogs-bridge` is loaded (`package reload all`).
2. Trigger client logs (e.g. `client_lua_run` a script that calls `Console.Log`/`Console.Error`).
3. Verify on the server: the logs appear in the server console (when `PrintToConsole` true) and are written to `clogs/<session>/<steamid>.log`.
4. Verify each stored line contains the correct player `ID` and `SteamID`.
5. Verify `clogs stop` halts capture, `clogs start` resumes, and `clogs set MinLogType Error` only forwards error-or-higher types.
6. Verify a `package reload all` (or server restart) produces a new `clogs/<session>/` folder and closes prior file handles cleanly.

### 3. Hardening
- Confirm no feedback loop: server printing received logs does not cause re-forwarding (server must not subscribe to `LogEntry` for forwarding).
- Confirm cross-session safety: stale in-flight `ClogsBridge:SubmitLog` events from before a reload are handled gracefully (malformed/empty payloads are dropped, no nil crashes).
- Confirm `File` handles are closed (no leaked/zero-byte files) after client disconnect and after reload.

## Acceptance Criteria
- [ ] `Tests/Client/CaptureTests.lua` and `Tests/Client/ReentrancyTests.lua` pass on a real client via collider (once supported).
- [ ] `ResolveDefaultMinType` returns the expected canonical type for the live client log level.
- [ ] A real client `Console.Error` round-trips to the server console and to `clogs/<session>/<steamid>.log`.
- [ ] Stored lines include correct player `ID` and `SteamID` for the sending client.
- [ ] `clogs stop` / `clogs start` correctly pause/resume forwarding.
- [ ] `clogs set MinLogType Error` forwards error-or-higher and drops lower types.
- [ ] `package reload all` creates a new session folder and closes prior handles.
- [ ] No feedback loop occurs under sustained logging.
- [ ] Stale/cross-session events are dropped without nil crashes.
- [ ] No leaked file handles after disconnect/reload (all files flushed and closed).

## Guidance

### File Locations
- `Tests/Client/CaptureTests.lua`, `Tests/Client/ReentrancyTests.lua`
- `Tests/Shared/FilterTests.lua` (extend)

### Code Patterns
- Use collider's remote-event expectation APIs (`ExpectRemoteEvent`, `CallRemoteAndWait`) where applicable.
- For client tests, follow collider's client-test layout under `Tests/Client/`.

### Naming Conventions
- Test files `PascalCase.lua`; describe/it blocks from collider's `lust` matchers.

### Testing Approach
- Use `nanos-middleware` commands (`server start`, `client start --light`, `server exec`, `client_lua_run`, `logs --target ...`) for end-to-end verification; stop clients before reading their logs to force flush.

## Questions for the Implementer
1. Does the installed collider version already support client-side test execution, or must this task wait for a collider update? (Idea states "not supported by collider yet".)
Wait for a collider update
2. Should E2E verification be automated via a script or performed manually via `nanos-middleware` and documented?
collider doesn't support spawning clients from the server but should be doable in the future.
3. Is a synthetic client-log trigger (`client_lua_run`) sufficient, or do we need a dedicated test client spawner?
No we'll run actual lua files tests on the client.
4. Should we assert exact console line formatting in E2E, or only presence of identity fields?
No exact console line check.
5. Any additional hardening targets (e.g. server-side per-player rate limit) to fold into this task?
No, next tasks.
