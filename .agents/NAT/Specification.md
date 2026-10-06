# ClogsBridge Package Specification

This document defines the comprehensive specification for **ClogsBridge**, a configurable logging bridge that captures client-side console logs (`LogEntry`) and forwards them to the server over the network for live printing and durable, per-session, per-client file storage.

---

## 1. Overview

### 1.1 Metadata
- **Created At**: 2026-08-13
- **Updated At**: 2026-08-13

### 1.2 Purpose
ClogsBridge forwards client console logs to the server in a reliable, identifiable, and configurable way. It lets AI agents, gamemodes, and developers read client-side logs without the usual engine flush problems, associating every log line with its source player (ID and SteamID) and organizing them into per-session, per-client files on disk.

### 1.3 Package Identity
- **Package Name**: `clogs-bridge`
- **Global Table**: `ClogsBridge`
- **Primary Location**: `Shared/` (config + settings + type definitions), `Client/` (log capture & forwarding), `Server/` (log receiving, printing, storage, commands)
- **Export**: `Package.Export("ClogsBridge", ClogsBridge)`

### 1.4 Dependencies
- **Required**: None (standalone Nanos World package)
- **Optional / Testing**: `collider` (test suite execution, server-side tests only for now)

---

## 2. Architecture

### 2.1 Module Structure

```
Packages/clogs-bridge/
├── Package.toml
├── docs/
│   ├── Idea.md
│   ├── Specification.md
│   └── rules.md
├── Server/
│   ├── Index.lua                 # Server entry point: subscribes remote event, registers commands
│   ├── Storage.lua               # Session folder & per-client log file management
│   └── Commands.lua              # clogs start / stop / set command implementations
├── Client/
│   ├── Index.lua                 # Client entry point: subscribes LogEntry, forwards logs
│   └── Capture.lua               # LogEntry capture, filtering, rate limiting, forwarding
├── Shared/
│   ├── Index.lua                 # Requires shared modules, builds ClogsBridge table
│   ├── Config.lua                # Default settings, settings accessors, type aliases
│   └── LogType.lua               # LogType severity mapping & filtering helpers
└── Tests/
    └── Server/                   # Server-side collider tests
        ├── ConfigTests.lua
        ├── FilterTests.lua
        └── StorageTests.lua
```

### 2.2 Entry Points

- **Shared/Index.lua**: Requires `Config.lua` and `LogType.lua`, assembles the `ClogsBridge` table (config accessors, LogType mapping) and exports it. Automatically loaded before `Client/Index.lua` and `Server/Index.lua`.
- **Client/Index.lua**: Requires `Capture.lua`; subscribes to the `LogEntry` event and starts forwarding client logs when enabled. Handles the fresh-join vs. package-reload local player state where relevant.
- **Server/Index.lua**: Requires `Storage.lua` and `Commands.lua`; subscribes to the remote log event, initializes the session folder, registers console commands, and iterates over existing connected players on load where necessary.

### 2.3 Data Flow

```
[Client]
LogEntry event (text, type)
      │  filter by settings (min type / explicit types)
      │  attach capture metadata (client timestamp)
      ▼
Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
      │  network
      ▼
[Server]
Events.SubscribeRemote("ClogsBridge:SubmitLog", handler)
      │  identify player (ID, SteamID) server-side
      │  apply server-side filtering
      ▼
   ┌─────────────┬──────────────┐
   ▼             ▼
Print         Store
Console.Log   clogs/<session>/<steamid>.log
```

---

## 3. API Design

### 3.1 Global Table: `ClogsBridge`

`ClogsBridge` is the single public API surface, available on both server and client (with side-specific behavior noted). It exposes settings accessors and a structured settings model.

```lua
---🟨 Shared
---The ClogsBridge public API namespace.
---@class ClogsBridge
ClogsBridge = {}
```

### 3.2 Settings Model

A single settings table drives all configurable behavior. Every feature can be toggled independently via shared config, the API, or the server-side command interface.

```lua
---🟨 Shared
---Runtime settings for the bridge.
---@class ClogsBridgeSettings
---@field Enabled boolean Master switch for the bridge (default true)
---@field PrintToConsole boolean Print received logs to the server console (default true)
---@field StoreToFile boolean Write received logs to per-client files (default true)
---@field BaseDirectory string Root directory for log files, relative to server root (default "clogs")
---@field MinLogType ClogsLogType Minimum log type forwarded, used when LogTypes is nil (default derived from Client.GetLogLevel())
---@field LogTypes ClogsLogType[]|nil Explicit set of log types to forward; overrides MinLogType when set
local ClogsBridgeSettings = {}
```

```lua
---🟨 Shared
---Canonical log type names (subset/alias of the engine LogType enum).
---@alias ClogsLogType
---| `"Display"`
---| `"Warning"`
---| `"Error"`
---| `"Debug"`
---| `"Verbose"`
---| `"Scripting"`
---| `"ScriptingWarn"`
---| `"ScriptingError"`
---| `"Chat"`
---| `"WebUI"`
---| `"Success"`
---| `"Fatal"`
```

### 3.3 Settings Accessors

```lua
---🟨 Shared
---Returns a copy of the current settings table.
---@return ClogsBridgeSettings settings
function ClogsBridge.GetSettings() end

---🟨 Shared
---Overrides a single setting by name.
---@param name string Setting name (e.g. "Enabled", "MinLogType", "BaseDirectory")
---@param value any New value for the setting
---@return boolean success
function ClogsBridge.SetSetting(name, value) end

---🟨 Shared
---Reads a single setting by name.
---@param name string Setting name
---@return any value
function ClogsBridge.GetSetting(name) end

---🟨 Shared
---Shortcut to enable or disable the whole bridge.
---@param enabled boolean
function ClogsBridge.SetEnabled(enabled) end

---🟨 Shared
---Returns whether the bridge is currently enabled.
---@return boolean enabled
function ClogsBridge.IsEnabled() end
```

### 3.4 Command Interface (Server)

The package registers a `clogs` console command namespace. Commands operate server-side and are idempotent.

| Command | Description |
| :--- | :--- |
| `clogs start` | Enable the bridge (equivalent to `clogs set Enabled true`) |
| `clogs stop` | Disable the bridge (equivalent to `clogs set Enabled false`) |
| `clogs set <setting> <value>` | Set a single setting, e.g. `clogs set MinLogType Error`, `clogs set PrintToConsole false`, `clogs set StoreToFile false` |
| `clogs status` | Print the current settings to the console |

### 3.5 Event Interface

| Event | Direction | Description |
| :--- | :--- | :--- |
| `ClogsBridge:SubmitLog` | Client → Server | Forwards a single captured log entry (text, type, client timestamp) |

The server derives player identity authoritatively from the remote `player` argument; it never trusts identity data from the payload.

---

## 4. Configuration

### 4.1 Shared Default Configuration

Defaults are defined in `Shared/Config.lua`. The default forwarding threshold derives from `Client.GetLogLevel()` on the client: by default only logs that would show in the client console are forwarded. Explicit `LogTypes` or `MinLogType` overrides take precedence.

```lua
---🟨 Shared
---Builds the default settings table.
---@return ClogsBridgeSettings settings
local function BuildDefaultSettings()
    return {
        Enabled = true,
        PrintToConsole = true,
        StoreToFile = true,
        BaseDirectory = "clogs",
        MinLogType = nil,   -- resolved on the client from Client.GetLogLevel()
        LogTypes = nil,     -- explicit override set
    }
end
```

### 4.2 Overriding Settings

1. **Shared config** (in `Shared/Config.lua`): define the base defaults.
2. **API**: any script calls `ClogsBridge.SetSetting("Name", value)`.
3. **Command**: server console `clogs set <setting> <value>`.

Server-side filtering settings (`PrintToConsole`, `StoreToFile`, `MinLogType`, `LogTypes`) are enforced on the server even though the client also pre-filters, so a gamemode can tighten (or loosen) the capture without client changes.

---

## 5. Client Log Capture & Filtering

### 5.1 LogEntry Subscription

The client subscribes to the engine `LogEntry` event, which fires for every log received on that client.

```lua
---🟧 Client
---Subscribes to the LogEntry event and begins forwarding captured logs.
function ClogsBridge.StartCapture()
    Events.Subscribe("LogEntry", function(text, log_type)
        ClogsBridge.HandleLogEntry(text, log_type)
    end)
end
```

### 5.2 Filtering

```lua
---🟧 Client
---Decides whether a log should be forwarded based on current settings.
---@param log_type LogType Engine log type of the entry
---@param settings ClogsBridgeSettings Current settings
---@return boolean should_forward
function ClogsBridge.ShouldForward(log_type, settings)
    if not settings.Enabled then return false end

    if settings.LogTypes then
        return ClogsBridge.LogTypeInSet(log_type, settings.LogTypes)
    end

    local min_type = settings.MinLogType or ClogsBridge.ResolveDefaultMinType()
    return ClogsBridge.LogTypeSeverity(log_type) >= ClogsBridge.LogTypeSeverity(min_type)
end
```

`ClogsBridge.ResolveDefaultMinType()` maps the integer returned by `Client.GetLogLevel()` to the nearest `ClogsLogType` severity, so the default behavior is "only send what the client console shows".

### 5.3 Forwarding

```lua
---🟧 Client
---Forwards a single log entry to the server over the network.
---@param text string Log message
---@param log_type LogType Engine log type
function ClogsBridge.SubmitLog(text, log_type)
    local entry = {
        Text = text,
        Type = ClogsBridge.LogTypeName(log_type),
        ClientTime = Client.GetTime(),
    }
    Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
end
```

### 5.4 Re-entrancy Guard

The bridge MUST NOT forward its own log output (see `.agents/NAT/rules.md`). A local guard flag suppresses capture while the bridge itself is logging, preventing a feedback loop.

---

## 6. Server Log Processing

### 6.1 Receiving Logs

```lua
---🟦 Server
---Handles a log entry submitted by a client.
---@param player Player The sending player
---@param entry table { Text = string, Type = string, ClientTime = integer }
function ClogsBridge.HandleRemoteLog(player, entry)
    -- Identify the source player authoritatively
    local identity = ClogsBridge.GetPlayerIdentity(player)

    -- Apply server-side filtering
    if not ClogsBridge.ServerShouldAccept(entry) then return end

    if ClogsBridge.GetSetting("PrintToConsole") then
        ClogsBridge.PrintLog(identity, entry)
    end

    if ClogsBridge.GetSetting("StoreToFile") then
        ClogsBridge.StoreLog(identity, entry)
    end
end

Events.SubscribeRemote("ClogsBridge:SubmitLog", ClogsBridge.HandleRemoteLog)
```

### 6.2 Player Identity

Every stored/printed log line is annotated with the source player's identity, derived server-side:

```lua
---🟦 Server
---Builds the identity block for a player.
---@param player Player
---@return table identity { ID = integer, SteamID = string, Name = string }
function ClogsBridge.GetPlayerIdentity(player)
    return {
        ID = player:GetID(),
        SteamID = player:GetSteamID(),
        Name = player:GetName(),
    }
end
```

### 6.3 Log Line Format

Stored and printed lines follow a stable, greppable format:

```
[<server_time>] [<client_time>] [<type>] <player_id> <steam_id> <player_name>: <text>
```

Example:

```
[1723545600] [1723545598] [Error] 1 76561198000000000 Alex: Something broke
```

---

## 7. File Storage & Session Management

### 7.1 Session Folders

On server package load, the bridge creates a new session folder under the base directory, named with a timestamp:

```
clogs/
└── 20260813-193000/          # one folder per session (package reload / server restart)
    ├── 76561198000000000.log  # one file per client (SteamID)
    ├── 76561198000000001.log
    └── ...
```

- The session id is derived from `Server.GetTime()` and/or a formatted timestamp (`os.date`).
- The session folder is created lazily and cached for the session lifetime; a new package reload creates a new folder.

### 7.2 File Handles

```lua
---🟦 Server
---Returns (opening if needed) the file handle for a given player's log in the current session.
---@param identity table Player identity
---@return File file
function ClogsBridge.GetPlayerLogFile(identity)
    local dir = string.format("%s/%s", ClogsBridge.GetSetting("BaseDirectory"), ClogsBridge.SessionId)
    File.CreateDirectory(dir)

    local path = string.format("%s/%s.log", dir, identity.SteamID)
    local file = File(path)
    file:Seek(file:Size())  -- append
    return file
end
```

> [!IMPORTANT]
> All `File` handles MUST be explicitly released with `file:Close()` (or `file:Flush()` + cached-close strategy) to release Nanos World file handles. The storage module maintains a per-client handle map and closes handles when a player disconnects.

### 7.3 Lifecycle

- `Player.Subscribe("Destroy", ...)` closes and removes the player's file handle.
- On package reload, existing handles are cleaned up and a new session folder is created.
- Every storage feature (`PrintToConsole`, `StoreToFile`) can be independently disabled via config/API/command.

---

## 8. Implementation Requirements

### 8.1 Code Standards
- Strictly follow `AGENTS.md`, `nanos-agent-tools/docs/lua-scripting-rules.md`, and `Packages/clogs-bridge/docs/rules.md`.
- All markdown, code, and comments in English.
- Use `local` for all variables; never cache top-level globals locally.
- Document all public functions and classes with LuaLS annotations and mandatory execution side indicators (`---🟨 Shared`, `---🟧 Client`, `---🟦 Server`).
- Use `string.format` for multi-part string construction.
- Never modify tables during iteration.

### 8.2 Naming Conventions
- **Package**: `clogs-bridge`
- **Global Table**: `ClogsBridge`
- **Classes**: `PascalCase` (e.g., `ClogsBridgeSettings`)
- **Functions**: `PascalCase` (e.g., `GetSettings`, `SubmitLog`, `HandleRemoteLog`)
- **Variables**: `snake_case` (e.g., `min_type`, `log_type`, `session_id`)
- **Events**: `ClogsBridge:PascalCase` (e.g., `ClogsBridge:SubmitLog`)
- **Commands**: lowercase prefix `clogs` (`clogs start`, `clogs stop`, `clogs set ...`)

### 8.3 Performance Considerations
- Rate-limit / batch client→server forwarding to avoid flooding the server on log bursts (configurable, e.g. max N entries per second).
- Use `string.format` and avoid repeated concatenation in hot log paths.
- Reuse per-client file handles instead of reopening files per log line.

### 8.4 Security Considerations
- Player identity (ID, SteamID) is always derived server-side; never trust client-sent identity.
- Validate the `entry` payload shape and types server-side before processing.
- Enforce server-side filtering and rate limiting to prevent log flooding / log injection.
- Sanitize the SteamID when used in file path construction (no path traversal).

---

## 9. Testing

### 9.1 Unit Tests (server-side via collider)
- `Tests/Server/ConfigTests.lua`: Default settings, `GetSettings`/`SetSetting`/`GetSetting` behavior, boolean default handling.
- `Tests/Server/FilterTests.lua`: `LogTypeSeverity`, `LogTypeInSet`, `ServerShouldAccept`, min-type threshold logic.
- `Tests/Server/StorageTests.lua`: Session folder creation, per-client file path construction, `GetPlayerIdentity`, log line formatting.

### 9.2 Integration Tests
- Server-side: remote log handling with mocked `player`/`entry` payloads, printing and storage behavior toggling.
- Client-side tests are deferred to a final task (not yet supported by collider); they will exercise `ShouldForward` against `Client.GetLogLevel()` and the `LogEntry` capture path.

### 9.3 Acceptance Criteria
- `clogs start` / `clogs stop` / `clogs set <setting> <value>` / `clogs status` all work and reflect in `GetSettings()`.
- Client logs are forwarded only according to the effective filter (default = client console level).
- Received logs are printed to the server console and stored in `clogs/<session>/<steamid>.log` when enabled.
- Each stored log line contains the source player's ID and SteamID.
- A new `clogs/<session>/` folder is created on each package reload / server restart.
- All server-side collider tests pass.

---

## 10. References

- **Nanos World API Documentation**: `nanos-docs-ai/official/api/`
- **LogEntry Event & LogType**: `nanos-docs-ai/official/api/StaticClasses/Console.json`
- **Client.GetLogLevel**: `nanos-docs-ai/official/api/StaticClasses/Client.json`
- **Agent Guidelines**: `nanos-agent-tools/AGENTS.md`
- **Lua Scripting Rules**: `nanos-agent-tools/docs/lua-scripting-rules.md`
- **Package Rules**: `Packages/clogs-bridge/docs/rules.md`
- **Collider Testing Framework**: `Packages/collider/`
