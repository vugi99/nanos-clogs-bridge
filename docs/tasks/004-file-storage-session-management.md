# Task 004: File Storage & Session Management

## Title
File Storage & Per-Session/Per-Client Log Files

## Objective
Implement durable storage on the server: create a timestamped session folder per package reload/server restart under `clogs/`, maintain one append-only log file per client (keyed by SteamID), write formatted log lines, and manage file handle lifecycle (open on demand, close on player destroy).

## Functional Specifications

### 1. `Server/Storage.lua`
Implement the storage module and wire it into `Server/Index.lua` (replace the task 003 `StoreLog` stub).

#### Session Folder
```lua
---🟦 Server
---Initializes the session folder and caches the session id for this package lifetime.
function ClogsBridge.InitSession() end

---🟦 Server
---Returns the current session id (timestamp-based).
---@return string session_id
function ClogsBridge.GetSessionId() end
```

- Session id format: a stable timestamp, e.g. `os.date("%Y%m%d-%H%M%S")` (fallback to `Server.GetTime()` if `os.date` is unavailable). A package reload or server restart generates a new id (module-local, reset on reload).
- Session folder path: `<BaseDirectory>/<session_id>` created with `File.CreateDirectory(path)`.

#### Per-Client File Handles
```lua
---🟦 Server
---Returns (opening if needed) the append-mode file handle for a player in the current session.
---@param identity table Player identity (must contain SteamID)
---@return File|nil file
function ClogsBridge.GetPlayerLogFile(identity) end
```

- Cache open handles in a module-local map keyed by sanitized SteamID.
- Path: `<BaseDirectory>/<session_id>/<sanitized_steam_id>.log`, opened with `File(path)`; verify with `IsGood()`/`IsBad()`.
- Append semantics: seek to end before writing (`file:Seek(file:Size())`), or keep the handle and write sequentially.
- Sanitize the SteamID before path construction (strip `/`, `\`, `..`; see `docs/rules.md`).

#### Writing & Formatting
```lua
---🟦 Server
---Writes a formatted log line for a player.
---@param identity table Player identity
---@param entry ClogsLogEntry
function ClogsBridge.StoreLog(identity, entry) end
```

- Reuse the same line format as `PrintLog` (task 003). Prefer a shared `ClogsBridge.FormatLogLine(identity, entry, server_time)` helper.
- Append a trailing newline `\n` to each stored line.
- Use `file:Write(...)` then `file:Flush()` so logs survive a crash/abrupt stop.

#### Lifecycle
```lua
---🟦 Server
---Closes and removes the file handle for a player.
---@param player Player
function ClogsBridge.ClosePlayerLog(player) end
```

- `Player.Subscribe("Destroy", ClogsBridge.ClosePlayerLog)`.
- On package reload/unload, close all open handles (iterate a collected list; do not modify the map during iteration).
- Always call `file:Close()` explicitly to release Nanos World File handles.

### 2. Server Integration
`Server/Index.lua` must call `ClogsBridge.InitSession()` on load and register the `Destroy` subscription. `ClogsBridge.StoreLog` is invoked from `HandleRemoteLog` only when `GetSetting("StoreToFile")` is true.

### 3. Co-located Tests
- `Tests/Server/StorageTests.lua`: session id generation (non-empty, distinct across `InitSession` calls simulating reload), sanitized SteamID path construction, handle caching keyed by SteamID, and `FormatLogLine`/`StoreLog` output correctness using a temporary `BaseDirectory` (clean up files after).
- Verify `File.CreateDirectory` returns true for a fresh directory and that files are created under the expected path.

## Acceptance Criteria
- [ ] `InitSession` creates `<BaseDirectory>/<session_id>` and sets `GetSessionId()`.
- [ ] A new `InitSession` call (simulating reload) produces a distinct session id and folder.
- [ ] `GetPlayerLogFile` returns the same cached handle for repeated calls with the same SteamID.
- [ ] SteamID is sanitized (`/`, `\`, `..` removed) before building the file path.
- [ ] `StoreLog` appends a correctly formatted line ending with `\n` (matching `PrintLog` format).
- [ ] `file:Write` is followed by `file:Flush()`; handles are closed via `file:Close()`.
- [ ] `Player.Subscribe("Destroy", ...)` closes and removes the player's handle.
- [ ] All open handles are closed on package unload without mutating the map during iteration.
- [ ] Writing to a temporary `BaseDirectory` creates files under `clogs-temp/<session>/<steamid>.log`.
- [ ] Server-side collider `StorageTests` pass (including cleanup of temp files).

## Guidance

### File Locations
- `Server/Storage.lua`
- `Server/Index.lua` (integration: `InitSession`, `Destroy` subscription, `StoreLog` hookup)
- `Tests/Server/StorageTests.lua`

### Code Patterns
- Maintain `local session_id` and `local player_files = {}` module-locals.
- Collect keys to close before iterating (no table mutation during `pairs`).
- Never use `io.open`; always the Nanos World `File` class.

### Naming Conventions
- Functions `PascalCase`; locals `snake_case`; base dir default `"clogs"`.

### Testing Approach
- Use a temporary base directory in tests and remove created files afterward (`File.Remove` / `File.GetFiles`).

## Questions for the Implementer
1. Session id format: `os.date("%Y%m%d-%H%M%S")` acceptable, or should it include the port/instance for multi-server hosts?
Add the port too.
2. Should each log file also include a one-line header on first open (e.g. session id + player name)?
In the name of the file + header.
3. Should `StoreLog` be synchronous per line, or buffer lines and flush on a timer (crash-safety vs. performance)?
Config setting to select between synchronous and async. Do async StoreLog by default.
4. Should we cap file size / rotate per session size limits, or leave unlimited for now?
Leave unlimited for now
5. Is it acceptable to keep a file handle per connected client for the whole session, or should handles be opened/closed per write?
Not acceptable as AI agents/external tools may read those during execution.