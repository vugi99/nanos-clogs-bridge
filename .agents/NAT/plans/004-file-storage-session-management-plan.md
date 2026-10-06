# Implementation Plan: File Storage & Per-Session/Per-Client Log Files

## Task Reference
- **Task File**: `.agents/NAT/tasks/004-file-storage-session-management.md`
- **Task Number**: 004
- **Priority**: Medium

## Questions and Recommendations

All implementer questions answered in the task file. Decisions locked in (two of these **override** the original task spec):

| # | Question | Decision |
| :--- | :--- | :--- |
| 1 | Session id format | **Include the server port**: `<YYYYMMDD-HHMMSS>-<port>` |
| 2 | File header | **Info in file name + a header line** on first write |
| 3 | Sync vs async `StoreLog` | **Config setting `StoreMode`**, `"async"` by default |
| 4 | File size cap | **Unlimited** for now |
| 5 | File handle strategy | **Open/close per write (no long-lived handles)** — AI agents/external tools read files during execution |

### Important Questions (resolved / overrides)
- **Q5 override**: The task spec's "cache a handle per client" is replaced by **open → write → flush → close per operation**. Async mode batches queued lines per file on a flush timer, but still opens/closes the file within each flush.
- **Q3 consequence**: `StoreMode` is a new string setting. `"sync"` writes immediately; `"async"` (default) enqueues lines and a `Timer` flushes them periodically.

### Nice-to-have (assumptions made)
- Async flush interval: module-local constant `ASYNC_FLUSH_MS = 250`.
- File name: `<sanitized_steam_id>_<sanitized_name>.log`.
- Header line: `# clogs-bridge session=<session_id> player=<name> steamid=<steam_id>`.

## Prerequisites
- [x] Task 001 (settings accessors incl. `SetSetting`), task 003 (`FormatLogLine`, `StoreLog` call site)
- [x] Nanos API verified: `File(path, truncate)` (truncate defaults false), `file:Seek/Write/Flush/Close/Size`, `File.Exists`, `File.CreateDirectory`, `Server.GetPort`, `Server.GetTime` (ms)

## Implementation Steps

### Step 1: `Shared/Config.lua` — Add `StoreMode` setting
**Goal**: Add the sync/async selector setting.
**Files**: `Shared/Config.lua`
**Actions**:
1. Add field `StoreMode` (`"async"` default) to `ClogsBridgeSettings` and `BuildDefaultSettings()`.
2. Extend `SetSetting` validation: `StoreMode` must be `"async"` or `"sync"`.
**Verification**: `SetSetting("StoreMode", "sync")` returns true; `SetSetting("StoreMode", "bogus")` returns false.

### Step 2: `Server/Storage.lua` — Session, Files, Queue
**Goal**: Implement session id, output dir, sanitization, header, async queue + flush, and sync write.
**Files**: `Server/Storage.lua`
**Actions**:
```lua
---🟦 Server
local session_id = nil
local write_queue = {}      -- array of { path = string, line = string }
local flush_timer_id = nil
local ASYNC_FLUSH_MS = 250

---🟦 Server
---Sanitizes a token for safe use in a file name.
---@param token string
---@return string sanitized
local function Sanitize(token)
    token = token:gsub("[/\\]", "_")
    token = token:gsub("%.%.", "_")
    token = token:gsub("[^%w_-]", "_")
    return token
end

---🟦 Server
---Initializes the session folder and starts the async flush timer.
function ClogsBridge.InitSession()
    session_id = string.format("%s-%d", os.date("%Y%m%d-%H%M%S"), Server.GetPort())
    File.CreateDirectory(ClogsBridge.GetOutputDir())
    if not flush_timer_id then
        flush_timer_id = Timer.SetInterval(ClogsBridge.FlushWriteQueue, ASYNC_FLUSH_MS)
    end
end

---🟦 Server
---@return string session_id
function ClogsBridge.GetSessionId()
    return session_id
end

---🟦 Server
---@return string dir BaseDirectory/session_id
function ClogsBridge.GetOutputDir()
    return string.format("%s/%s", ClogsBridge.GetSetting("BaseDirectory"), session_id)
end

---🟦 Server
---Builds the per-client log file path (name + steamid in the name).
---@param identity table
---@return string path
function ClogsBridge.GetLogFilePath(identity)
    local name = string.format("%s_%s.log",
        Sanitize(identity.SteamID), Sanitize(identity.Name))
    return string.format("%s/%s", ClogsBridge.GetOutputDir(), name)
end

---🟦 Server
---Writes a header line when the file does not yet exist.
---@param file File
---@param identity table
local function WriteHeaderIfNew(file, path, identity)
    if File.Exists(path) then return end
    file:Write(string.format("# clogs-bridge session=%s player=%s steamid=%s\n",
        session_id, identity.Name, identity.SteamID))
end

---🟦 Server
---Appends a single formatted line to a file (open/append/flush/close).
---@param path string
---@param identity table
---@param line string
local function AppendLine(path, identity, line)
    local file = File(path, false)
    if not file:IsGood() then
        Console.Warn(string.format("clogs: failed to open %s", path))
        return
    end
    WriteHeaderIfNew(file, path, identity)
    file:Seek(file:Size())
    file:Write(line .. "\n")
    file:Flush()
    file:Close()
end

---🟦 Server
---Flushes the async write queue to disk (grouped per file, order preserved).
function ClogsBridge.FlushWriteQueue()
    if #write_queue == 0 then return end

    local by_path = {}
    for _, item in ipairs(write_queue) do
        by_path[item.path] = by_path[item.path] or { identity = item.identity, lines = {} }
        table.insert(by_path[item.path].lines, item.line)
    end
    write_queue = {}

    for path, group in pairs(by_path) do
        local file = File(path, false)
        if file:IsGood() then
            WriteHeaderIfNew(file, path, group.identity)
            file:Seek(file:Size())
            for _, line in ipairs(group.lines) do
                file:Write(line .. "\n")
            end
            file:Flush()
            file:Close()
        end
    end
end

---🟦 Server
---Stores a formatted log line according to StoreMode.
---@param identity table
---@param entry ClogsLogEntry
function ClogsBridge.StoreLog(identity, entry)
    local line = ClogsBridge.FormatLogLine(identity, entry)
    local path = ClogsBridge.GetLogFilePath(identity)

    if ClogsBridge.GetSetting("StoreMode") == "sync" then
        AppendLine(path, identity, line)
    else
        table.insert(write_queue, { path = path, identity = identity, line = line })
    end
end

---🟦 Server
---Flushes pending writes and stops the timer (called on unload).
function ClogsBridge.ShutdownStorage()
    if flush_timer_id then
        Timer.ClearInterval(flush_timer_id)
        flush_timer_id = nil
    end
    ClogsBridge.FlushWriteQueue()
end
```
Notes:
- `WriteHeaderIfNew` uses `File.Exists` before writing, so the header is written exactly once per session file.
- No per-client handle map; every write opens/closes. External readers see flushed content between flushes.
- `os.date` produces a timestamp with a space in `%Y%m%d-%H%M%S`? No — format `"%Y%m%d-%H%M%S"` has no space (safe for a folder name).

**Verification**: manual `lua_run` to write test lines and inspect `clogs/<session>/...` on disk.

### Step 3: `Server/Index.lua` — Integration & Unload
**Goal**: Wire session init and unload cleanup.
**Files**: `Server/Index.lua`
**Actions**:
```lua
Package.Require("Server/Storage.lua")
ClogsBridge.InitSession()

Package.Subscribe("Unload", function()
    ClogsBridge.ShutdownStorage()
end)
```
- `HandleRemoteLog` already calls `ClogsBridge.StoreLog` (task 003). No `Player.Subscribe("Destroy")` needed (no per-player handles to clean).
**Verification**: `package reload all` creates a new session folder; previous folder closes cleanly.

### Step 4: Co-located Tests
**Goal**: Test session id, path building, sanitization, formatting, and queue/flush.
**Files**: `Tests/Server/StorageTests.lua`
**Actions**:
```lua
Collider.describe("ClogsBridge storage", function()
    Collider.before(function()
        ClogsBridge.SetSetting("BaseDirectory", "clogs-temp")
        ClogsBridge.InitSession()
    end)

    Collider.it("session id contains a timestamp and port", function()
        local id = ClogsBridge.GetSessionId()
        Collider.expect(id).to.match("%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-%d+")
    end)

    Collider.it("builds a sanitized file path", function()
        local identity = { SteamID = "76561198000000000", Name = "A/../lex" }
        local path = ClogsBridge.GetLogFilePath(identity)
        Collider.expect(path).to.include("76561198000000000_A___lex.log")
        Collider.expect(path).to_not.include("/A/")
    end)

    Collider.it("formats and stores a line", function()
        ClogsBridge.SetSetting("StoreMode", "sync")
        local identity = { ID = 1, SteamID = "s1", Name = "n" }
        ClogsBridge.StoreLog(identity, { Text = "hello", Type = "Display", ClientTime = 1723545598000, Count = 1 })
        -- read back via File and assert the line is present
        local path = ClogsBridge.GetLogFilePath(identity)
        local f = File(path)
        local content = f:Read()
        f:Close()
        Collider.expect(content).to.include("hello")
    end)

    Collider.after(function()
        ClogsBridge.ShutdownStorage()
        ClogsBridge.SetSetting("BaseDirectory", "clogs")
    end)
end)
```
**Verification**: `collider ptest clogs-bridge` — all green. Clean up `clogs-temp/` afterwards.

## File Changes Summary

### New Files
- `Server/Storage.lua` — session, sanitization, header, async queue, sync/async writes
- `Tests/Server/StorageTests.lua`

### Modified Files
- `Server/Index.lua` — `InitSession` + `Unload` hookup
- `Shared/Config.lua` — add `StoreMode` setting + validation

## Testing Strategy

### Unit Tests
- Session id format (timestamp + port), sanitization, path building, sync `StoreLog` writes a readable line, async queue flush.

### Integration Tests
- Deferred to task 005 (reload produces a new folder, external-tool readability).

### Manual Testing
- Trigger client logs; confirm files under `clogs/<session>/<steamid>_<name>.log` contain header + lines and are readable while the server runs.

## Risk Assessment

### Technical Risks
- **`File.Exists` timing**: header check races with concurrent async flushes; acceptable since only one flush runs at a time (single timer + module-local state).
- **Losing pending async lines on crash**: `ShutdownStorage` flushes on graceful unload; hard crash may lose un-flushed lines (documented trade-off of async mode; `StoreMode="sync"` avoids it).

### Dependencies
- Task 001 (settings), task 003 (`FormatLogLine`, `StoreLog` call site).

## Estimated Time
- **Estimated Time**: 4 hours

## Next Steps
- [x] Questions answered (in task file)
- [x] Decisions incorporated (incl. two spec overrides)
- [ ] Approve plan and begin `code-task`
