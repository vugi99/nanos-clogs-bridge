# Implementation Plan: Server Log Receiving, Identity & Console Commands

## Task Reference
- **Task File**: `.agents/NAT/tasks/003-server-log-receiving-runtime-control.md`
- **Task Number**: 003
- **Priority**: High

## Questions and Recommendations

All implementer questions answered in the task file. Decisions locked in:

| # | Question | Decision |
| :--- | :--- | :--- |
| 1 | `PrintLog` testability | **Add pure `FormatLogLine` helper** (testable) + thin `Console.*` call |
| 2 | Malformed entry handling | **Throttled `Console.Warn`** (max one per second) |
| 3 | Command value parser quoting | **Single tokens only**, no spaces/quotes |
| 4 | `clogs status` content | Also display **session id + file output directory** |
| 5 | Server rate limiting | Deferred to **task 007** (not implemented here) |

### Important Questions (resolved)
- **Log line format** (from task 002 Q5): use the game-style timestamp `YYYY-MM-DD HH:MM:SS`, derived from `entry.ClientTime` (ms, Unix epoch). Line format:

```
<YYYY-MM-DD HH:MM:SS>  <TYPE>  [<name> <id> <steam_id>] <text>
```

- Multiplier suffix ` (xN)` appended when `entry.Count > 1` (entry already carries `Count = 1` from task 002; full buffering lands in task 006).

### Nice-to-have (assumptions made)
- `Console.Error` for `Error`/`ScriptingError`/`Fatal`; `Console.Warn` for `Warning`/`ScriptingWarn`; `Console.Log` otherwise.
- `FormatLogLine` falls back to `Server.GetTime()` when `entry.ClientTime` is nil.

## Prerequisites
- [x] Task 001 complete (`GetSetting`/`SetSetting`, `LogTypeSeverity` with string support)
- [x] Task 002 complete (client sends `ClogsBridge:SubmitLog` entries)
- [x] Nanos API verified: `Events.SubscribeRemote`, `Console.RegisterCommand(command, callback, description, parameters)`, `Player:GetID/GetSteamID/GetName`, `Server.GetTime` (ms)

## Implementation Steps

### Step 1: `Server/Index.lua` — Receiving, Identity, Formatting, Printing
**Goal**: Subscribe to the remote event and implement validation → identity → filter → print.
**Files**: `Server/Index.lua`
**Actions**:
```lua
Package.Require("Server/Commands.lua")

local last_malformed_warn_ms = 0

---🟦 Server
---@param player Player
---@return table identity { ID = integer, SteamID = string, Name = string }
function ClogsBridge.GetPlayerIdentity(player)
    return {
        ID = player:GetID(),
        SteamID = player:GetSteamID(),
        Name = player:GetName(),
    }
end

---🟦 Server
---Pure formatter producing a game-style log line.
---@param identity table
---@param entry ClogsLogEntry
---@return string line
function ClogsBridge.FormatLogLine(identity, entry)
    local ts = entry.ClientTime or Server.GetTime()
    local time_str = os.date("%Y-%m-%d %H:%M:%S", ts / 1000)
    local type_name = entry.Type or "Display"

    local line = string.format("%s  %s  [%s %d %s] %s",
        time_str, type_name, identity.Name, identity.ID, identity.SteamID, entry.Text)

    if entry.Count and entry.Count > 1 then
        line = string.format("%s (x%d)", line, entry.Count)
    end
    return line
end

---🟦 Server
---Server-side acceptance filter (string-based).
---@param entry ClogsLogEntry
---@return boolean accept
function ClogsBridge.ServerShouldAccept(entry)
    if ClogsBridge.GetSetting("Enabled") == false then return false end

    local log_types = ClogsBridge.GetSetting("LogTypes")
    if log_types then
        return ClogsBridge.LogTypeInSet(entry.Type, log_types)
    end

    local min_type = ClogsBridge.GetSetting("MinLogType")
    if min_type then
        return ClogsBridge.LogTypeSeverity(entry.Type) >= ClogsBridge.LogTypeSeverity(min_type)
    end

    return true
end

---🟦 Server
---Prints a formatted line, routing to Console.Error/Warn/Log by type.
---@param identity table
---@param entry ClogsLogEntry
function ClogsBridge.PrintLog(identity, entry)
    local line = ClogsBridge.FormatLogLine(identity, entry)
    local t = entry.Type
    if t == "Error" or t == "ScriptingError" or t == "Fatal" then
        Console.Error(line)
    elseif t == "Warning" or t == "ScriptingWarn" then
        Console.Warn(line)
    else
        Console.Log(line)
    end
end

---🟦 Server
---@param player Player
---@param entry ClogsLogEntry
function ClogsBridge.HandleRemoteLog(player, entry)
    if type(entry) ~= "table"
        or type(entry.Text) ~= "string"
        or type(entry.Type) ~= "string" then
        local now = Server.GetTime()
        if now - last_malformed_warn_ms >= 1000 then
            last_malformed_warn_ms = now
            Console.Warn("ClogsBridge dropped a malformed log entry.")
        end
        return
    end

    local identity = ClogsBridge.GetPlayerIdentity(player)

    if not ClogsBridge.ServerShouldAccept(entry) then return end

    if ClogsBridge.GetSetting("PrintToConsole") == true then
        ClogsBridge.PrintLog(identity, entry)
    end

    if ClogsBridge.GetSetting("StoreToFile") == true then
        ClogsBridge.StoreLog(identity, entry) -- implemented in task 004
    end
end

Events.SubscribeRemote("ClogsBridge:SubmitLog", ClogsBridge.HandleRemoteLog)
```
Notes:
- `StoreLog` is a stub in this task (early return) and completed in task 004.
- Throttled warning uses a 1000 ms window; no `[ClogsBridge]` prefix on any `Console.*` output (per `.agents/NAT/rules.md`).

**Verification**: `package reload all`; `lua_run` a synthetic `ClogsBridge.HandleRemoteLog` call with a mock player.

### Step 2: `Server/Commands.lua` — `clogs` Command Family
**Goal**: Register `clogs` and implement `start`/`stop`/`set`/`status`.
**Files**: `Server/Commands.lua`
**Actions**:
```lua
---🟦 Server
local function PrintHelp()
    Console.Log("clogs <start|stop|set <setting> <value>|status>")
end

---🟦 Server
local function ParseBool(value)
    if value == "true" then return true end
    if value == "false" then return false end
    return nil
end

---🟦 Server
local function HandleSet(setting, value)
    if not setting or not value then
        Console.Warn("usage: clogs set <setting> <value>")
        return
    end
    local v = value
    if setting == "Enabled" or setting == "PrintToConsole" or setting == "StoreToFile" then
        v = ParseBool(value)
        if v == nil then
            Console.Warn(string.format("clogs set %s: expected true or false", setting))
            return
        end
    end
    if ClogsBridge.SetSetting(setting, v) then
        Console.Log(string.format("clogs: set %s = %s", setting, tostring(v)))
    end
end

---🟦 Server
local function HandleStatus()
    local s = ClogsBridge.GetSettings()
    Console.Log(string.format("Enabled=%s PrintToConsole=%s StoreToFile=%s BaseDirectory=%s MinLogType=%s LogTypes=%s",
        tostring(s.Enabled), tostring(s.PrintToConsole), tostring(s.StoreToFile),
        tostring(s.BaseDirectory), tostring(s.MinLogType), tostring(s.LogTypes)))
    local session_id = ClogsBridge.GetSessionId and ClogsBridge.GetSessionId() or "N/A"
    Console.Log(string.format("Session=%s OutputDir=%s/%s",
        session_id, s.BaseDirectory, session_id))
end

---🟦 Server
---@param ... string
function ClogsBridge.OnClogsCommand(...)
    local args = { ... }
    local sub = args[1]
    if sub == "start" then
        ClogsBridge.SetEnabled(true)
        Console.Log("clogs: bridge started")
    elseif sub == "stop" then
        ClogsBridge.SetEnabled(false)
        Console.Log("clogs: bridge stopped")
    elseif sub == "set" then
        HandleSet(args[2], args[3])
    elseif sub == "status" then
        HandleStatus()
    else
        PrintHelp()
    end
end

Console.RegisterCommand("clogs", ClogsBridge.OnClogsCommand,
    "clogs bridge control", { "start", "stop", "set <setting> <value>", "status" })
```
Notes:
- Single-token args only (no spaces/quotes), per decision.
- `HandleStatus` references `GetSessionId`/`GetOutputDir` from task 004 defensively (`N/A` until then).

**Verification**: run `clogs`, `clogs status`, `clogs start`, `clogs stop`, `clogs set Enabled false`, `clogs set Bogus x`.

### Step 3: Co-located Tests
**Goal**: Test formatting, filtering, validation, and command handling.
**Files**: `Tests/Server/RemoteHandlerTests.lua`, `Tests/Server/CommandTests.lua`
**Actions**:
```lua
-- Tests/Server/RemoteHandlerTests.lua
Collider.describe("ClogsBridge remote handler", function()
    local function MockPlayer()
        return {
            GetID = function() return 1 end,
            GetSteamID = function() return "76561198000000000" end,
            GetName = function() return "Alex" end,
        }
    end

    Collider.it("formats a log line", function()
        local identity = { ID = 1, SteamID = "76561198000000000", Name = "Alex" }
        local entry = { Text = "Something broke", Type = "Error", ClientTime = 1723545598000, Count = 1 }
        local line = ClogsBridge.FormatLogLine(identity, entry)
        Collider.expect(line).to.include("[Alex 1 76561198000000000] Something broke")
        Collider.expect(line).to.include("Error")
        Collider.expect(line).to_not.include("(x")
    end)

    Collider.it("appends multiplier when Count > 1", function()
        local identity = { ID = 1, SteamID = "s", Name = "n" }
        local entry = { Text = "x", Type = "Display", ClientTime = 1, Count = 5 }
        Collider.expect(ClogsBridge.FormatLogLine(identity, entry)).to.include("(x5)")
    end)

    Collider.it("ServerShouldAccept respects settings", function()
        ClogsBridge.SetSetting("MinLogType", "Error")
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Error" })).to.equal(true)
        Collider.expect(ClogsBridge.ServerShouldAccept({ Type = "Warning" })).to.equal(false)
        ClogsBridge.SetSetting("MinLogType", nil)
    end)

    Collider.it("drops malformed entries", function()
        -- Hard to assert console output; at minimum assert no error is raised
        ClogsBridge.HandleRemoteLog(MockPlayer(), nil)
        ClogsBridge.HandleRemoteLog(MockPlayer(), { Text = 42, Type = "Error" })
    end)
end)
```
```lua
-- Tests/Server/CommandTests.lua
Collider.describe("ClogsBridge commands", function()
    Collider.it("start and stop toggle Enabled", function()
        ClogsBridge.OnClogsCommand("stop")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(false)
        ClogsBridge.OnClogsCommand("start")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(true)
    end)

    Collider.it("set parses booleans", function()
        ClogsBridge.OnClogsCommand("set", "Enabled", "false")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(false)
        ClogsBridge.OnClogsCommand("set", "Enabled", "true")
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(true)
    end)

    Collider.it("set rejects unknown setting without crashing", function()
        ClogsBridge.OnClogsCommand("set", "Bogus", "x")
    end)

    Collider.it("no-arg command prints help without crashing", function()
        ClogsBridge.OnClogsCommand()
    end)
end)
```
**Verification**: `collider ptest clogs-bridge` — all green.

## File Changes Summary

### New Files
- `Server/Commands.lua` — `clogs` command family
- `Tests/Server/RemoteHandlerTests.lua`, `Tests/Server/CommandTests.lua`

### Modified Files
- `Server/Index.lua` — remote handler, identity, `FormatLogLine`, `PrintLog`, `ServerShouldAccept`

## Testing Strategy

### Unit Tests
- `FormatLogLine` (incl. multiplier), `ServerShouldAccept`, command handlers, malformed-entry drop.

### Integration Tests
- Deferred to task 005 (real client round-trip + console observation).

### Manual Testing
- Run `clogs status`/`set`/`start`/`stop` in the server console; trigger client logs.

## Risk Assessment

### Technical Risks
- **`os.date` availability**: Lua 5.4.8 in Nanos exposes `os.date`. If blocked, fall back to numeric `entry.ClientTime`. Verify during implementation.
- **`StoreLog` stub**: `HandleRemoteLog` calls `StoreLog` only when `StoreToFile` is true; ensure a stub exists in `Server/Index.lua` (or guard with `if ClogsBridge.StoreLog`) so task 003 works before task 004.

### Dependencies
- Task 001 required; task 002 for live data; task 004 for storage (stubbed here).

## Estimated Time
- **Estimated Time**: 4 hours

## Next Steps
- [x] Questions answered (in task file)
- [x] Decisions incorporated
- [ ] Approve plan and begin `code-task`
