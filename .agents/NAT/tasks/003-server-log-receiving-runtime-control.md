# Task 003: Server Log Receiving & Runtime Control

## Title
Server Log Receiving, Identity & Console Commands

## Objective
Implement the server side of the transport: subscribe to the `ClogsBridge:SubmitLog` remote event, derive authoritative player identity, apply server-side filtering, print received logs to the console, and register the `clogs` console command family (`start`, `stop`, `set <setting> <value>`, `status`).

## Functional Specifications

### 1. `Server/Index.lua`
Subscribe to the remote event and register commands on load.

```lua
Package.Require("Server/Commands.lua")

Events.SubscribeRemote("ClogsBridge:SubmitLog", ClogsBridge.HandleRemoteLog)
```

### 2. `Server/Index.lua` — Receiving & Processing

```lua
---🟦 Server
---Handles a log entry submitted by a client.
---@param player Player The sending player
---@param entry ClogsLogEntry Forwarded entry
function ClogsBridge.HandleRemoteLog(player, entry) end
```

```lua
---🟦 Server
---Builds the identity block for a player, authoritatively.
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

```lua
---🟦 Server
---Server-side acceptance filter.
---@param entry ClogsLogEntry
---@return boolean accept
function ClogsBridge.ServerShouldAccept(entry) end
```

#### Validation & Filtering
`HandleRemoteLog` MUST, in order:
1. Validate `entry` is a table with a string `Text` and a string `Type`; otherwise drop and (optionally) warn once.
2. Derive identity via `GetPlayerIdentity(player)` (never from the payload).
3. If `ServerShouldAccept(entry)` is false, drop the entry (server-side `Enabled`/`MinLogType`/`LogTypes` enforcement).
4. If `GetSetting("PrintToConsole")` is true, call `ClogsBridge.PrintLog(identity, entry)`.
5. If `GetSetting("StoreToFile")` is true, call `ClogsBridge.StoreLog(identity, entry)` (implemented in task 004; provide a stub returning early if storage module is not yet present).

### 3. `Server/Index.lua` — Console Printing

```lua
---🟦 Server
---Prints a received log line to the server console.
---@param identity table Player identity
---@param entry ClogsLogEntry
function ClogsBridge.PrintLog(identity, entry) end
```

Format each line using `string.format` (game-style format chosen in task 002 Q5 answer):

```
<time> <type> [<name> <id> <steam_id>] <text> (x<count>)
```

Example: `2026-08-13 21:06:52  Error  [Alex 1 76561198000000000] Something broke`

- `<time>` is the client timestamp (`entry.ClientTime`) rendered as `YYYY-MM-DD HH:MM:SS`; `Server.GetTime()` is used as fallback when the client timestamp is missing.
- A ` (xN)` multiplier suffix is appended when `entry.Count > 1` (stacking lands in task 006).
- Do NOT prefix output with `[ClogsBridge]` (see `.agents/NAT/rules.md`).
- Use `Console.Log`, `Console.Warn`, or `Console.Error` based on the entry type severity (e.g. Error/ScriptingError/Fatal → `Console.Error`; Warning/ScriptingWarn → `Console.Warn`; else `Console.Log`).

### 4. `Server/Commands.lua` — Console Command Family
Register a single `clogs` command and parse subcommands.

```lua
Console.RegisterCommand("clogs", ClogsBridge.OnClogsCommand,
    "clogs bridge control", { "start", "stop", "set <setting> <value>", "status" })
```

```lua
---🟦 Server
---Handles the clogs command and dispatches subcommands.
---@param ... string Raw arguments (first arg is subcommand)
function ClogsBridge.OnClogsCommand(...) end
```

| Subcommand | Behavior |
| :--- | :--- |
| `start` | `SetSetting("Enabled", true)`; print confirmation. |
| `stop` | `SetSetting("Enabled", false)`; print confirmation. |
| `set <setting> <value>` | Parse value by type (bool/string); call `SetSetting`; print result or error. |
| `status` | Print current settings via `GetSettings()`. |
| (none / unknown) | Print usage/help. |

- `set` value parsing: for `Enabled`/`PrintToConsole`/`StoreToFile` accept `true`/`false` (case-insensitive); for `BaseDirectory`/`MinLogType`/`LogTypes` accept strings (comma-separated list for `LogTypes`).
- Errors (unknown setting, invalid value) print a clear message and do not crash.

### 5. Co-located Tests
- `Tests/Server/RemoteHandlerTests.lua`: `HandleRemoteLog` with a mocked `player` (stub `GetID`/`GetSteamID`/`GetName`) and valid/invalid `entry` payloads; verify identity derivation, validation drops, and that printing/storage toggles are respected.
- `Tests/Server/CommandTests.lua`: exercise `OnClogsCommand` for `start`/`stop`/`set`/`status`/unknown, asserting settings mutations and error paths.

## Acceptance Criteria
- [ ] `Events.SubscribeRemote("ClogsBridge:SubmitLog", ...)` is registered exactly once on load.
- [ ] `HandleRemoteLog` drops non-table entries or entries with non-string `Text`/`Type`.
- [ ] Identity is always derived from the remote `player`, never from the payload.
- [ ] `ServerShouldAccept` respects `Enabled`, `MinLogType` and `LogTypes` server-side.
- [ ] `PrintLog` produces the game-style line format including client time, type, id, steam id, and name (format chosen in task 002 Q&A; server time used as fallback).
- [ ] Printing is skipped when `PrintToConsole` is false; storage is skipped when `StoreToFile` is false.
- [ ] Error/Fatal type entries print via `Console.Error`; Warning type via `Console.Warn`.
- [ ] `clogs start` sets `Enabled=true`; `clogs stop` sets `Enabled=false`.
- [ ] `clogs set Enabled false` and `clogs set BaseDirectory logs` mutate settings and report success.
- [ ] `clogs set UnknownSetting x` and `clogs` (no args) print help/error without crashing.
- [ ] `clogs status` prints all current settings.
- [ ] Server-side collider tests (`RemoteHandlerTests`, `CommandTests`) pass.

## Guidance

### File Locations
- `Server/Index.lua`, `Server/Commands.lua`
- `Tests/Server/RemoteHandlerTests.lua`, `Tests/Server/CommandTests.lua`

### Code Patterns
- Reuse `ClogsBridge.GetSetting`/`SetSetting` from task 001; do not duplicate settings state.
- Guard remote input; only warn (not crash) on malformed payloads.
- Keep `StoreLog`/`PrintLog` split so storage (task 004) is independently toggleable.

### Naming Conventions
- Functions `PascalCase`; locals `snake_case`; command prefix `clogs` (lowercase).

### Testing Approach
- Use collider mocks for `player` and assert on captured `Console.*` output where feasible, or refactor `PrintLog` into a pure `ClogsBridge.FormatLogLine(identity, entry, server_time)` helper (testable) plus a thin `Console.*` call.

## Questions for the Implementer
1. Should `PrintLog` route through a pure `FormatLogLine` helper for testability, or is direct `Console.*` output acceptable with manual verification?
add helper for testability.
2. Should malformed entries be silently dropped or produce a throttled `Console.Warn`?
produce a throttled `Console.Warn`
3. Should the command value parser accept quoted strings (spaces in `BaseDirectory`) or only single tokens?
No, the Console.RegisterCommand of nanos world doesn't handle that well, single strings, no spaces allowed.
4. Should `clogs status` also display the current session id and file output directory?
Yes
5. Should we rate-limit the number of forwarded logs processed per second on the server (in addition to client-side, deferred in task 002)?
Write a new task for rate limiting the processing serverside.