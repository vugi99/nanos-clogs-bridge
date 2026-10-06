# Task 002: Client Log Capture & Forwarding

## Title
Client LogEntry Capture, Filtering & Forwarding

## Objective
Implement the client side of the bridge: subscribe to the engine `LogEntry` event, filter entries using the shared `ShouldForward` logic, resolve the default minimum type from `Client.GetLogLevel()`, guard against re-entrancy, and forward captured entries to the server via `Events.CallRemote`.

## Functional Specifications

### 1. `Client/Index.lua`
Wire up capture on load, respecting the fresh-join vs. package-reload local-player rule (only relevant if any player-dependent logic is added; capture itself can start immediately).

```lua
Package.Require("Client/Capture.lua")
ClogsBridge.StartCapture()
```

### 2. `Client/Capture.lua`

#### Resolve Default Min Type
Map the integer from `Client.GetLogLevel()` to the nearest canonical `ClogsLogType` severity.

```lua
---🟧 Client
---Maps the client console log level to the nearest canonical min type.
---@return string|nil min_type Canonical name, or nil if the level is unresolvable
function ClogsBridge.ResolveDefaultMinType()
    local level = Client.GetLogLevel()
    return ClogsBridge.LogTypeFromLevel(level)
end
```

- `ClogsBridge.LogTypeFromLevel(level)` is a pure helper (preferably added to `Shared/LogType.lua` so it is server-testable): map engine log-level integers to the closest canonical name. Document the mapping; return `nil` for unrecognized levels.

#### Subscribe & Forward
```lua
---🟧 Client
---Subscribes to the LogEntry event and begins forwarding captured logs.
function ClogsBridge.StartCapture()
    Events.Subscribe("LogEntry", ClogsBridge.HandleLogEntry)
end
```

```lua
---🟧 Client
---Handles a single engine log entry.
---@param text string Log message
---@param log_type LogType Engine log type
function ClogsBridge.HandleLogEntry(text, log_type)
    if ClogsBridge.IsCapturing() then return end

    local settings = ClogsBridge.GetSettings()
    local min_type = ClogsBridge.ResolveDefaultMinType()
    if not ClogsBridge.ShouldForward(log_type, settings, min_type) then return end

    local entry = {
        Text = text,
        Type = ClogsBridge.LogTypeName(log_type),
        ClientTime = Client.GetTime(),
    }

    Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
end
```

#### Re-entrancy Guard
The bridge must not forward its own log output (see `.agents/NAT/rules.md`).

```lua
local is_capturing = false

---🟧 Client
---Returns whether the bridge is currently emitting its own log output.
---@return boolean capturing
function ClogsBridge.IsCapturing()
    return is_capturing
end

---🟧 Client
---Sets the re-entrancy guard state around bridge-originated logging.
---@param capturing boolean
function ClogsBridge.SetCapturing(capturing)
    is_capturing = capturing
end
```

Any `Console.Log`/`Warn`/`Error` emitted by the bridge on the client must be wrapped with `SetCapturing(true)` / `SetCapturing(false)` so it is not re-captured.

### 3. Entry Payload Shape (shared contract)
The forwarded entry MUST carry only non-sensitive, non-identity fields:

```lua
---🟨 Shared
---A single forwarded log entry.
---@class ClogsLogEntry
---@field Text string Log message
---@field Type string Canonical log type name
---@field ClientTime integer Client timestamp
local ClogsLogEntry = {}
```

### 4. Co-located Tests
Since collider does not yet run client-side tests, move the pure decision logic into `Shared/LogType.lua` (`LogTypeFromLevel`, `ShouldForward`) and test it server-side:

- Add `Tests/Server/FilterTests.lua` cases for `LogTypeFromLevel` (valid + unrecognized levels → `nil`) and `ShouldForward` using the client resolution path.
- Add `Tests/Server/EntryTests.lua` (or extend `FilterTests.lua`) to verify the canonical `Type` name produced by `LogTypeName` for each engine `LogType` value.

## Acceptance Criteria
- [ ] `Client/Index.lua` requires `Capture.lua` and calls `ClogsBridge.StartCapture()` once.
- [ ] `StartCapture` subscribes to `LogEntry` with a single handler and does not subscribe multiple times on re-run.
- [ ] `HandleLogEntry` returns immediately when `IsCapturing()` is true (no forwarding).
- [ ] `HandleLogEntry` does not forward when `ShouldForward` returns false.
- [ ] Forwarded payload contains exactly `Text`, `Type`, `ClientTime` and no identity fields.
- [ ] `Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)` is used for forwarding.
- [ ] `ResolveDefaultMinType` uses `Client.GetLogLevel()` and returns a canonical name or `nil`.
- [ ] `LogTypeFromLevel` is pure and server-testable; unrecognized level returns `nil`.
- [ ] Bridge-originated client console output is wrapped with the capturing guard (no self-forwarding).
- [ ] Server-side collider tests for `LogTypeFromLevel`/`ShouldForward`/`LogTypeName` pass.

## Guidance

### File Locations
- `Client/Index.lua`, `Client/Capture.lua`
- `Shared/LogType.lua` (add `LogTypeFromLevel`, `LogTypeName` if not already in task 001)
- `Tests/Server/FilterTests.lua`, `Tests/Server/EntryTests.lua`

### Code Patterns
- Subscribe once; guard against duplicate subscriptions on package reload (check/clear via `Events.Unsubscribe` or a subscription flag).
- Use `local` for all variables; never cache `Events`/`Client` globally.
- Follow `.agents/NAT/rules.md`: re-entrancy guard and no self-forwarding.

### Naming Conventions
- Functions `PascalCase`; locals `snake_case`; event `ClogsBridge:SubmitLog`.

### Testing Approach
- Pure logic in `Shared/` tested server-side via collider. Actual `LogEntry` capture and `CallRemote` wire-up verified in task 005 (client-side tests).

## Questions for the Implementer
1. How should the `Client.GetLogLevel()` integer map to canonical types? (Provide/confirm the exact level→type mapping table.)
A: No, Config.toml says: (1) normal, (2) debug or (3) verbose should be easy enough to map.
2. Should duplicate `StartCapture` calls be idempotent (single subscription) or allow re-subscription? (Idempotent proposed.)
A: allow a single subscription, store the capturing state to prevent multiple subs, warning on re sub
3. Should we batch/buffer rapid logs (rate-limit) on the client, or forward each entry immediately for now? (Spec defers rate limiting; confirm.)
A: we forward immediately for now, write a new task for buffering. (We should never drop logs), maybe stack the exact same ones and show a multiplier in the logs using buffer.
4. Should the re-entrancy guard be a counter (nested logging) instead of a boolean flag?
boolean flag seems okay for me
5. Is `Client.GetTime()` the desired client timestamp, or should we also capture a monotonic tick for ordering?
Client.GetTime() is precise enough for timestamp, write the time in logs using the game format: 2026-08-13 21:06:52  SCRIPT  [api-benchmark] Benchmarking Console.Log...

