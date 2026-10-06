# Implementation Plan: Server → Client Settings Sync

## Task Reference
- **Task File**: `.agents/NAT/tasks/009-server-client-settings-sync.md`
- **Task Number**: 009
- **Priority**: Medium

## Engine Assumption Register

| # | Assumption | Status | Evidence |
| :--- | :--- | :--- | :--- |
| A1 | `Events.BroadcastRemote(event_name, reliability, ...)` sends a remote event from the server to **all** connected clients | **VERIFIED** | `nanos-docs-ai/official/api/StaticClasses/Events.json` (authority: server) |
| A2 | `Events.CallRemote(event_name, player, reliability, ...)` sends a remote event from the server to a **single** player | **VERIFIED** | `nanos-docs-ai/official/api/StaticClasses/Events.json` (authority: server, parameter `player`) |
| A3 | `Events.SubscribeRemote(event_name, callback)` can be registered on the **client** to receive server→client events | **VERIFIED** | `Events.json` (SubscribeRemote authority: both); standard server→client pattern per `nanos-agent-tools/AGENTS.md` §Server vs Client Boundaries |
| A4 | Remote events are not self-delivered (server broadcast does not need a local apply — `HandleSet` already applied the value locally) | **VERIFIED** | `nanos-docs-ai/verified_engine_behaviors.md` §3 (line 113) |
| A5 | `Player.Subscribe("Ready", callback)` fires when a connecting client has finished loading, with the `Player` as first argument | **VERIFIED** | Live spike 2026-08-15: server-side `Player.Subscribe("Ready", ...)` incremented a probe counter exactly once when a second client joined (offline mode, two local clients). `Player.Ready` fires after the client loaded the map and all entities (Player.json), so client-side `SubscribeRemote` handlers are live before the replay. Full late-joiner proof: `clogs set StackIdentical false` with no client connected, then a fresh client joined and `client_lua_run GetSetting("StackIdentical")` echoed `false` (Ready replay applied) |
| A6 | `Reliability.Reliable` is a valid enum for `BroadcastRemote`/`CallRemote` | **VERIFIED** | `Events.json` (default parameter value of both) |

## Questions and Recommendations

### Blocking Questions
*(none — all task questions answered in the ticket)*

### Important Questions (resolved by user)

**I1 — Should `clogs start`/`clogs stop` sync `Enabled` to clients too?** (task Q4 extension)
- *Answer*: **Yes.** `clogs start`/`clogs stop` call `ClogsBridge.SetEnabled` directly (bypassing `HandleSet`), which would leave the client's `Enabled` stale. Route all three paths (`start`, `stop`, `set Enabled`) through a single sync helper so the master switch stays consistent everywhere.
- *Decision*: `SyncSettingToClients` helper in `Server/Index.lua`; `OnClogsCommand` start/stop branches call it after `SetEnabled`.

**I2 — Late-joiner replay payload format.** (task Q3 answer: replay on join this task)
- *Answer*: **Single snapshot event** `{ settings = { Name = value, ... } }` sent via `Events.CallRemote("ClogsBridge:SyncSetting", player, Reliability.Reliable, snapshot)` on `Player.Subscribe("Ready", ...)`.
- *Decision*: The client handler `ClogsBridge.HandleSyncSetting(payload)` accepts **both** shapes: single-setting `{ name, value }` (from live broadcasts) and snapshot `{ settings = {...} }` (from join replay). Nil-valued settings are omitted from the snapshot by `pairs()`; the client default is nil anyway, so no stale-value risk (a client can only diverge via manual `client_lua_run`, which is out of scope).

### Nice-to-have Questions (assumptions)

**N1 — `clogs status` annotation format.** Server-only settings get a `[server-only]` suffix on their line plus a summary line stating that client-consumed settings sync to clients automatically (and on join).

## Prerequisites
- [ ] Tasks 001–008 implemented (bridge foundation, capture, storage, buffering, rate limiting, tests)
- [ ] `collider` + `agent-tools` in `Config.toml [game].packages` (client-side test execution, per plan 005)
- [ ] Collider baseline: record `collider ptest clogs-bridge` pass count before edits

## Implementation Steps

### Step 1: `ClogsBridge.IsClientSetting` in `Shared/Config.lua`
**Goal**: Single source of truth for the client-consumed settings list (7 settings).
**Files**: `Shared/Config.lua`
**Actions**:
1. Add the client-consumed list next to `KNOWN_SETTINGS`:
   ```lua
   ---🟨 Shared
   ---Client-consumed settings replicated to clients on `clogs set` and on join.
   ---@type string[]
   local CLIENT_SETTINGS = {
       "Enabled", "MinLogType", "LogTypes",
       "BufferEnabled", "FlushIntervalMs", "StackIdentical", "BufferMaxEntries",
   }
   ```
2. Add the predicate (mirrors `IsKnownSetting` style):
   ```lua
   ---🟨 Shared
   ---Returns whether a setting is consumed on the client and must be synced.
   ---@param name string Setting name
   ---@return boolean is_client_setting
   function ClogsBridge.IsClientSetting(name)
       for _, client_name in ipairs(CLIENT_SETTINGS) do
           if client_name == name then
               return true
           end
       end
       return false
   end
   ```
**Verification**: `collider ptest clogs-bridge` still green (no behavior change); `IsClientSetting` covered by the CommandTests assertions in Step 5.

### Step 2: Server sync helpers + join replay in `Server/Index.lua`
**Goal**: Broadcast a single setting change; replay the snapshot to a joining player.
**Files**: `Server/Index.lua`
**Actions**:
1. Add the broadcast helper (called by the command layer):
   ```lua
   ---🟦 Server
   ---Replicates a client-consumed setting change to all connected clients.
   ---No-op for server-only settings (filtered by the caller via IsClientSetting).
   ---@param setting string Setting name
   ---@param value any New value
   function ClogsBridge.SyncSettingToClients(setting, value)
       Events.BroadcastRemote("ClogsBridge:SyncSetting", Reliability.Reliable, {
           name = setting, value = value,
       })
   end
   ```
2. Add the snapshot replay helper (nil values are dropped by `pairs()` — acceptable, see I2):
   ```lua
   ---🟦 Server
   ---Replays the current client-consumed settings to a single player (join).
   ---@param player Player The player that just joined
   function ClogsBridge.SyncSettingsToPlayer(player)
       local snapshot = {}
       for _, name in ipairs(CLIENT_SETTINGS_PROXY or {}) do snapshot[name] = ClogsBridge.GetSetting(name) end
       Events.CallRemote("ClogsBridge:SyncSetting", player, Reliability.Reliable, {
           settings = snapshot,
       })
   end
   ```
   *(`CLIENT_SETTINGS_PROXY` placeholder — iterate the exported `IsClientSetting` list by filtering `GetSettings()` keys instead: `for name in pairs(ClogsBridge.GetSettings()) do if ClogsBridge.IsClientSetting(name) then snapshot[name] = ... end end` — no table mutation during iteration, AGENTS.md.)*
3. Register the join replay (once at load):
   ```lua
   Player.Subscribe("Ready", function(player)
       ClogsBridge.SyncSettingsToPlayer(player)
   end)
   ```
**Verification**: Unit-covered via patched `Events.CallRemote` in Step 5; live timing (A5) verified in Step 8 E2E.

### Step 3: Broadcast from the command layer in `Server/Commands.lua`
**Goal**: `clogs set` (client-consumed only), `clogs start`, and `clogs stop` sync to clients.
**Files**: `Server/Commands.lua`
**Actions**:
1. In `HandleSet`, after the successful `SetSetting`, add the broadcast (task §1 pattern):
   ```lua
   if ClogsBridge.SetSetting(setting, parsed_value) then
       Console.Log(string.format("clogs: set %s = %s", setting, tostring(parsed_value)))
       if ClogsBridge.IsClientSetting(setting) then
           ClogsBridge.SyncSettingToClients(setting, parsed_value)
       end
   end
   ```
2. In `OnClogsCommand`, route start/stop through the sync helper (I1):
   ```lua
   if sub == "start" then
       ClogsBridge.SetEnabled(true)
       ClogsBridge.SyncSettingToClients("Enabled", true)
       Console.Log("clogs: bridge started")
   elseif sub == "stop" then
       ClogsBridge.SetEnabled(false)
       ClogsBridge.SyncSettingToClients("Enabled", false)
       Console.Log("clogs: bridge stopped")
   ```
**Verification**: `collider ptest clogs-bridge` green; new CommandTests (Step 5) assert broadcast shape and server-only exclusion.

### Step 4: Client apply handler in `Client/Index.lua`
**Goal**: Client subscribes once and applies synced settings (single or snapshot), idempotently, without re-broadcasting.
**Files**: `Client/Index.lua`
**Actions**:
1. Add the exported handler (testable directly, matching the `HandleLogEntry` direct-drive test style):
   ```lua
   ---🟧 Client
   ---Applies a settings sync payload from the server. Accepts a single-setting
   ---payload ({ name, value }) or a snapshot payload ({ settings = {...} }).
   ---Malformed payloads are ignored; validation lives in SetSetting.
   ---@param payload table Payload table
   function ClogsBridge.HandleSyncSetting(payload)
       if type(payload) ~= "table" then return end
       if type(payload.settings) == "table" then
           for name, value in pairs(payload.settings) do
               if ClogsBridge.IsClientSetting(name) then
                   ClogsBridge.SetSetting(name, value)
               end
           end
       elseif type(payload.name) == "string" then
           ClogsBridge.SetSetting(payload.name, payload.value)
       end
   end
   ```
   - Side hooks fire automatically: `SetSetting` already calls `RestartFlushTimer` (`FlushIntervalMs`) and `OnBufferEnabledChanged` (`BufferEnabled`) — both idempotent on the client (confirmed `Shared/Config.lua:135-140`, `Client/Buffer.lua:64-78`). No client re-broadcast → no loop.
2. Subscribe once at the end of the file:
   ```lua
   Events.SubscribeRemote("ClogsBridge:SyncSetting", ClogsBridge.HandleSyncSetting)
   ```
**Verification**: `client_lua_run ClogsBridge.HandleSyncSetting({ name = "StackIdentical", value = false })` → `client_lua_run ClogsBridge.GetSetting("StackIdentical")` echoes `false`; restore with `true`.

### Step 5: Server-side sync tests in `Server/Tests/CommandTests.lua`
**Goal**: Deterministic assertions that broadcasts/replay are emitted for client-consumed settings only.
**Files**: `Server/Tests/CommandTests.lua`
**Actions**: Add a `CaptureBroadcast`-style helper (mirror `CaptureWarns` in `RateLimitTests.lua` — patch `Events.BroadcastRemote`, restore via `pcall`) and these cases:
1. `set` broadcasts a single-setting payload for a client-consumed setting:
   ```lua
   local captured = CaptureBroadcast(function()
       ClogsBridge.OnClogsCommand("set", "StackIdentical", "false")
   end)
   -- membership: find { "ClogsBridge:SyncSetting", Reliability.Reliable, { name = "StackIdentical", value = false } }
   ClogsBridge.OnClogsCommand("set", "StackIdentical", "true")   -- restore
   ```
2. `set` does **not** broadcast server-only settings (`RateLimitEnabled false` → no `SyncSetting` capture; restore to `true`).
3. `set` with an invalid value does **not** broadcast (`set Enabled maybe` → no capture, no crash).
4. `start`/`stop` broadcast `Enabled` (I1): `OnClogsCommand("stop")` → capture contains `{ name = "Enabled", value = false }`; then `start` restores.
5. `SyncSettingsToPlayer` sends one snapshot payload with exactly the 7 client-consumed keys and no server-only keys (mock player object, patch `Events.CallRemote`; assert `settings.StackIdentical`/`settings.RateLimitEnabled == nil` membership).
**Verification**: `collider ptest clogs-bridge` server suite green.

### Step 6: Client-side sync test in `Client/Tests/SettingsSyncTests.lua` (new)
**Goal**: The sync handler applies settings and ignores malformed payloads (task AC: "new/updated client test asserting `ClogsBridge:SyncSetting` applies the setting").
**Files**: `Client/Tests/SettingsSyncTests.lua` (new, per task 005 layout)
**Actions**: Synchronous tests driving `ClogsBridge.HandleSyncSetting` directly, with state restore:
1. Single-setting payload applies: `HandleSyncSetting({ name = "StackIdentical", value = false })` → `GetSetting("StackIdentical") == false`; restore `true`.
2. Snapshot payload applies all client-consumed keys: `HandleSyncSetting({ settings = { BufferEnabled = false, FlushIntervalMs = 1000 } })` → both applied (hooks fire idempotently); restore to defaults (restart flush timer — mirror `RestoreState` in `Client/Tests/BufferTests.lua:16`).
3. Malformed payloads are ignored without crashing: `HandleSyncSetting("garbage")`, `HandleSyncSetting({ name = 42 })`, `HandleSyncSetting({})` → settings unchanged.
4. Unknown setting name via sync does not crash (validation warns in `SetSetting`).
**Verification**: `collider ptest clogs-bridge` client suite green + `collider ptest collider` external enumeration stays at 0 errors.

### Step 7: Documentation — `README.md` + `clogs status`
**Goal**: Document the settings split and sync behavior (task §2).
**Files**: `README.md`, `Server/Commands.lua`
**Actions**:
1. `README.md` — new "Settings split" section after the settings intro: table of **client-consumed** (`Enabled`, `MinLogType`, `LogTypes`, `BufferEnabled`, `FlushIntervalMs`, `StackIdentical`, `BufferMaxEntries`) vs **server-only** (`PrintToConsole`, `StoreToFile`, `BaseDirectory`, `StoreMode`, `RateLimitEnabled`, `MaxLogsPerSecond`, `GlobalMaxLogsPerSecond`) settings; note that `clogs set` (and `clogs start`/`clogs stop`) automatically syncs client-consumed settings to connected clients, and that joining clients receive the current snapshot.
2. `HandleStatus` — append ` [server-only]` to the server-only setting lines and add a closing line: `Client-consumed settings (Enabled, MinLogType, LogTypes, BufferEnabled, FlushIntervalMs, StackIdentical, BufferMaxEntries) sync to clients automatically.`
**Verification**: `clogs status` output is unambiguous; README renders correctly.

### Step 8: End-to-End verification (manual, via nanos-middleware)
**Goal**: Prove every acceptance criterion live.
**Files**: none (verification only)
**Actions** (all via `runner.py`):
1. `server start`, `client start`, `signals wait --client-ready`.
2. **Live set reaches client**: `server exec "clogs set StackIdentical false"` then `server exec "client_lua_run ClogsBridge.GetSetting('StackIdentical')"` → echoes `false` (no `client_lua_run SetSetting` needed). Then trigger 3 rapid identical `Console.Log` markers via `client_lua_run` and confirm the session file shows no `(x3)` stacking. Restore `true`.
3. **Filter threshold**: `clogs set MinLogType Error` → `Console.Log` marker dropped client-side, `Console.Error` marker forwarded; restore.
4. **Flush interval hook**: `clogs set FlushIntervalMs 1000` → `client_lua_run GetSetting` echoes `1000`; logs still flow (timer restarted, no crash); restore.
5. **Server-only not broadcast**: `clogs set RateLimitEnabled false` → `client_lua_run ClogsBridge.GetSetting("RateLimitEnabled")` still echoes `true`; restore.
6. **No loop**: after the syncs, `clogs status` + session file show no runaway growth (no self-capture amplification).
7. **Late joiner (A5 spike)**: `clogs set StackIdentical false` with **no** client connected; then `client start` + `signals wait --client-ready`; `client_lua_run GetSetting("StackIdentical")` → `false` (Ready replay worked); restore.
8. `clogs stop`/`clogs start` → `client_lua_run ClogsBridge.IsEnabled()` mirrors the server value both ways.
**Verification**: every AC above ticks green; server log free of `nil`/traceback errors.

## File Changes Summary

### New Files
- `Client/Tests/SettingsSyncTests.lua` — sync handler unit tests (single/snapshot apply, malformed payloads, state restore)

### Modified Files
- `Shared/Config.lua` — `CLIENT_SETTINGS` list + `ClogsBridge.IsClientSetting(name)`
- `Server/Index.lua` — `SyncSettingToClients`, `SyncSettingsToPlayer`, `Player.Subscribe("Ready", ...)` replay
- `Server/Commands.lua` — broadcast in `HandleSet`; `Enabled` sync on `start`/`stop`; `[server-only]` status annotations
- `Client/Index.lua` — `HandleSyncSetting` + `Events.SubscribeRemote("ClogsBridge:SyncSetting", ...)`
- `Server/Tests/CommandTests.lua` — broadcast/replay/snapshot assertions (patched `Events.BroadcastRemote`/`Events.CallRemote`)
- `README.md` — settings split table + sync/join-replay notes

## Testing Strategy

### Unit Tests
- `Server/Tests/CommandTests.lua`: broadcast emitted for client-consumed only; no broadcast on invalid values; start/stop sync `Enabled`; snapshot replay shape
- `Client/Tests/SettingsSyncTests.lua`: single + snapshot apply; malformed payloads ignored; unknown names no-crash; state restored

### Integration Tests
- `collider ptest clogs-bridge` (server + client dispatch)
- `collider ptest collider` — external client enumeration of `clogs-bridge/Client/Tests` stays at 0 errors

### Manual Testing
- Step 8 E2E: live set → client, filter threshold, flush-interval hook, server-only exclusion, no loop, late-joiner replay, start/stop

## Risk Assessment

### Technical Risks
- [Player Ready replay timing unverified (A5)]: confirmed by the late-joiner E2E step; if `Ready` is too early, switch to `Player.Subscribe("Possess", ...)` — same helper, one-line change
- [Client test mutates shared settings / stops the flush timer]: every test restores settings and restarts the timer (`RestoreState` pattern from `BufferTests.lua`)
- [Snapshot `pairs()` drops nil values]: acceptable — client defaults are nil; documented in plan (I2)
- [Broadcast with zero clients]: `BroadcastRemote` is a documented no-op on an empty client list; no special handling needed (task §1)
- [Client applies snapshot → side hooks fire on join]: idempotent (`RestartFlushTimer` no-ops when the timer is not yet started, `Client/Buffer.lua:65`)

### Dependencies
- Tasks 001–008 (all implemented)
- `nanos-middleware` + `agent-tools` for live verification

## Estimated Time
- **Estimated Time**: 3–4 hours (Config 0.25h, server helpers 0.5h, commands 0.5h, client handler 0.5h, server tests 0.5h, client test 0.5h, docs 0.25h, E2E 0.75h)

## Next Steps
- [x] Answer questions above (I1: sync on start/stop; I2: single snapshot event)
- [x] Approve implementation plan
- [x] Begin implementation via `code-task` (run the A5 Ready spike before building on it)

## Implementation Notes (2026-08-15)

- **A5 verified live** (see the assumption register): the Ready replay was proven end-to-end with the late-joiner E2E test.
- **CommandTests broadcast isolation**: the new `CaptureBroadcast`/`CaptureCallRemote` helpers wrap every `OnClogsCommand` call that touches a client-consumed setting. Without this, server tests live-broadcast settings (e.g. `LogTypes = {Error, Warning}`) into connected clients whose suites run later in the same session — the direct-API restores never broadcast, leaving clients polluted and breaking `FilterTests`/`CaptureTests`/`ReentrancyTests` (10 errors observed live). This is now covered by design.
- **`clogs set` numeric parse fix**: `HandleSet` did not parse `FlushIntervalMs`/`BufferMaxEntries` as numbers (values fell through as strings and failed `SetSetting` validation), so the flush-interval sync AC could not be met. Added both to the `tonumber` branch (`fix(task-009)` commit).
- **Full-suite results**: 128 passes / 0 errors with 2 clients, 95 passes / 0 errors and 100 passes / 0 errors with 1 client (before/after task 010 additions), `collider ptest collider` 221 passes / 0 errors.
