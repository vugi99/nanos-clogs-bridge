# Implementation Plan: Client LogEntry Capture, Filtering & Forwarding

## Task Reference
- **Task File**: `.agents/NAT/tasks/002-client-log-capture-forwarding.md`
- **Task Number**: 002
- **Priority**: High

## Questions and Recommendations

All implementer questions answered in the task file. Decisions locked in:

| # | Question | Decision |
| :--- | :--- | :--- |
| 1 | `Client.GetLogLevel()` → type mapping | Config.toml defines **1=normal, 2=debug, 3=verbose**. Map `1→"Display"`, `2→"Debug"`, `3→"Verbose"` |
| 2 | Duplicate `StartCapture` | **Single subscription**, store capture state, **warn on re-subscribe** |
| 3 | Buffering | **Forward immediately** for now; buffering deferred to task 006 |
| 4 | Re-entrancy guard type | **Boolean flag** |
| 5 | Timestamp | `Client.GetTime()` (ms) is sufficient; format using game format `YYYY-MM-DD HH:MM:SS` (formatting implemented in task 003) |

### Important Questions (resolved)
- `LogTypeFromLevel` is a pure helper placed in `Shared/LogType.lua` so it is server-testable; unrecognized level returns `nil` (and `ShouldForward` then fails-open per task 001).

### Nice-to-have (assumptions made)
- `LogTypeFromLevel(2)` = `"Debug"` maps to severity 2, which means debug level forwards everything except `Verbose`; `LogTypeFromLevel(1)` = `"Display"` forwards everything except `Debug` and `Verbose`.

## Prerequisites
- [x] Task 001 (foundation) complete: `ClogsBridge`, `ShouldForward`, `LogTypeName` available in `Shared/`
- [x] Nanos API verified: `Events.Subscribe`, `Events.CallRemote` (client→server overload: `(event_name, reliability, ...)`), `Client.GetTime` (ms), `Client.GetLogLevel` (integer)

## Implementation Steps

### Step 1: Add `LogTypeFromLevel` to `Shared/LogType.lua`
**Goal**: Provide a pure, server-testable level→type mapping.
**Files**: `Shared/LogType.lua`
**Actions**:
```lua
---🟨 Shared
---Maps a client console log level (1=normal, 2=debug, 3=verbose) to a canonical min type.
---@param level integer
---@return string|nil name
function ClogsBridge.LogTypeFromLevel(level)
    if level == 1 then return "Display" end
    if level == 2 then return "Debug" end
    if level == 3 then return "Verbose" end
    return nil
end
```
**Verification**: extend `Tests/Server/FilterTests.lua` (Step 4).

### Step 2: `Client/Capture.lua` — Capture, Filter, Forward
**Goal**: Implement the LogEntry handler with re-entrancy guard and immediate forwarding.
**Files**: `Client/Capture.lua`
**Actions**:
```lua
---🟧 Client
local is_capturing = false
local is_subscribed = false

---🟧 Client
---@return boolean capturing
function ClogsBridge.IsCapturing()
    return is_capturing
end

---🟧 Client
---@param capturing boolean
function ClogsBridge.SetCapturing(capturing)
    is_capturing = capturing
end

---🟧 Client
---Maps the client console log level to the nearest canonical min type.
---@return string|nil min_type
function ClogsBridge.ResolveDefaultMinType()
    return ClogsBridge.LogTypeFromLevel(Client.GetLogLevel())
end

---🟧 Client
---Subscribes to the LogEntry event (idempotent: warns and no-ops on re-subscribe).
function ClogsBridge.StartCapture()
    if is_subscribed then
        Console.Warn("ClogsBridge capture already started; ignoring duplicate StartCapture.")
        return
    end
    is_subscribed = true
    Events.Subscribe("LogEntry", ClogsBridge.HandleLogEntry)
end

---🟧 Client
---Handles a single engine log entry.
---@param text string
---@param log_type LogType
function ClogsBridge.HandleLogEntry(text, log_type)
    if is_capturing then return end

    local settings = ClogsBridge.GetSettings()
    local min_type = ClogsBridge.ResolveDefaultMinType()
    if not ClogsBridge.ShouldForward(log_type, settings, min_type) then return end

    local entry = {
        Text = text,
        Type = ClogsBridge.LogTypeName(log_type),
        ClientTime = Client.GetTime(),
        Count = 1,
    }

    Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
end
```
Notes:
- `Count = 1` added now so the payload is already forward-compatible with task 006 (server defaults `Count` to 1 when absent).
- `StartCapture` warns (not crashes) on duplicate subscribe, per decision.

### Step 3: `Client/Index.lua` Wiring
**Goal**: Load capture module and start capture.
**Files**: `Client/Index.lua`
**Actions**:
```lua
Package.Require("Client/Capture.lua")
ClogsBridge.StartCapture()
```
**Verification**: `package reload all`; client logs begin appearing server-side once task 003 is done.

### Step 4: Co-located Tests (server-side, pure logic)
**Goal**: Test the pure mapping/filtering additions.
**Files**: `Tests/Server/FilterTests.lua` (extend), `Tests/Server/EntryTests.lua` (new)
**Actions**:
```lua
-- Tests/Server/FilterTests.lua (extend)
Collider.it("LogTypeFromLevel maps levels", function()
    Collider.expect(ClogsBridge.LogTypeFromLevel(1)).to.equal("Display")
    Collider.expect(ClogsBridge.LogTypeFromLevel(2)).to.equal("Debug")
    Collider.expect(ClogsBridge.LogTypeFromLevel(3)).to.equal("Verbose")
    Collider.expect(ClogsBridge.LogTypeFromLevel(9)).to.equal(nil)
end)
```
```lua
-- Tests/Server/EntryTests.lua
Collider.describe("ClogsBridge entry naming", function()
    Collider.it("LogTypeName covers all enum values", function()
        Collider.expect(ClogsBridge.LogTypeName(LogType.Display)).to.equal("Display")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Warning)).to.equal("Warning")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Error)).to.equal("Error")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Debug)).to.equal("Debug")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Verbose)).to.equal("Verbose")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Scripting)).to.equal("Scripting")
        Collider.expect(ClogsBridge.LogTypeName(LogType.ScriptingWarn)).to.equal("ScriptingWarn")
        Collider.expect(ClogsBridge.LogTypeName(LogType.ScriptingError)).to.equal("ScriptingError")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Chat)).to.equal("Chat")
        Collider.expect(ClogsBridge.LogTypeName(LogType.WebUI)).to.equal("WebUI")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Success)).to.equal("Success")
        Collider.expect(ClogsBridge.LogTypeName(LogType.Fatal)).to.equal("Fatal")
    end)
end)
```
**Verification**: `collider ptest clogs-bridge` — all green. Actual `LogEntry` capture/`CallRemote` wire-up is verified in task 005 (client tests).

## File Changes Summary

### New Files
- `Client/Capture.lua` — capture, filtering, re-entrancy guard, forwarding
- `Tests/Server/EntryTests.lua` — `LogTypeName` coverage

### Modified Files
- `Client/Index.lua` — require + `StartCapture()`
- `Shared/LogType.lua` — add `LogTypeFromLevel`
- `Tests/Server/FilterTests.lua` — add `LogTypeFromLevel` cases

## Testing Strategy

### Unit Tests
- `LogTypeFromLevel` (valid levels + unknown → nil).
- `LogTypeName` full enum coverage.

### Integration Tests
- Deferred to task 005 (real client round-trip).

### Manual Testing
- With server running: `client_lua_run Console.Log("hello clogs")` and observe forwarding once task 003 exists.

## Risk Assessment

### Technical Risks
- **Duplicate subscription on reload**: `Events.Subscribe` re-registers on reload only if `is_subscribed` was reset (module-local resets on reload, so it re-subscribes once). Confirmed safe.
- **`Reliability.Reliable` overload**: client→server `CallRemote(event_name, reliability, ...)` verified in API.

### Dependencies
- Task 001 (foundation) — required. Task 003 (server) — needed for end-to-end verification only.

## Estimated Time
- **Estimated Time**: 3 hours

## Next Steps
- [x] Questions answered (in task file)
- [x] Decisions incorporated
- [ ] Approve plan and begin `code-task`
