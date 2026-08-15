# Task 009: Server → Client Settings Sync

## Title
Server → Client Settings Sync

## Objective
`clogs set <setting> <value>` mutates only the **server-side** copy of the shared settings table, so client-consumed settings (`BufferEnabled`, `StackIdentical`, `MinLogType`, `LogTypes`, `FlushIntervalMs`, `BufferMaxEntries`, `Enabled`) remain stale on connected clients — the workaround today is a manual `client_lua_run ClogsBridge.SetSetting(...)`. Replicate these settings to connected clients (a small remote event) so a single server command takes effect everywhere, and document the split in the README/status output.

## Background

- `Shared/Config.lua` is loaded on **both** sides, each holding its own independent `settings` table. `ClogsBridge.SetSetting` only changes the local table.
- `clogs set` is a **server** console command (`Server/Commands.lua` `HandleSet` → `ClogsBridge.SetSetting`), so it never reaches clients.
- Client-consumed settings (read in `Client/Capture.lua`, `Client/Buffer.lua`): `Enabled`, `MinLogType`, `LogTypes`, `BufferEnabled`, `FlushIntervalMs`, `StackIdentical`, `BufferMaxEntries`.
- Server-only settings (no client effect): `PrintToConsole`, `StoreToFile`, `BaseDirectory`, `StoreMode`, `RateLimitEnabled`, `MaxLogsPerSecond`, `GlobalMaxLogsPerSecond`.
- `MinLogType`/`LogTypes` are also re-checked server-side in `ServerShouldAccept` (defense in depth), but the **client** is where the primary filtering and buffering happen, so these must sync to clients too.

## Functional Specifications

### 1. Replicate client-consumed settings to clients (preferred)
- In `Server/Commands.lua` `HandleSet`, after `ClogsBridge.SetSetting(setting, parsed_value)` succeeds, broadcast the change to all clients:
  ```lua
  Events.BroadcastRemote("ClogsBridge:SyncSetting", Reliability.Reliable, { name = setting, value = parsed_value })
  ```
- In `Client/Index.lua`, subscribe once to `ClogsBridge:SyncSetting` and apply the received change with `ClogsBridge.SetSetting(name, value)` (idempotent; validation already lives in `SetSetting`). Do not re-broadcast from the client (prevents loops).
- Only sync **client-consumed** settings (list above). Broadcasting server-only settings is harmless but noisy; restrict the list for clarity.
- Ensure the sync is **ordering-safe**: `SetSetting` already triggers side hooks on the client (`RestartFlushTimer` for `FlushIntervalMs`, `OnBufferEnabledChanged` for `BufferEnabled`). Confirm these fire correctly on the client when the value arrives via sync.
- Handle the "no clients connected" case gracefully: `BroadcastRemote` with zero clients is a no-op; nothing special required.

### 2. Document the split (both, plus fallback)
- Update `README.md` to state which settings are server-only vs client-consumed, and note that `clogs set` now syncs client-consumed settings automatically.
- If the replication approach is deferred, `clogs status` output (`Server/Commands.lua` `HandleStatus`) must clearly mark which settings are server-only and note that client settings require `client_lua_run ClogsBridge.SetSetting(...)`.

## Acceptance Criteria

- [ ] `clogs set BufferEnabled false` on the server also disables buffering on connected clients (no `client_lua_run` needed); verify via a live client (e.g. `clogs status` no longer reflects client-side divergence, or a client-side `ClogsBridge.GetSetting("BufferEnabled")` returns `false`).
- [ ] `clogs set StackIdentical false` reaches the client and stops `(xN)` stacking of subsequently forwarded logs.
- [ ] `clogs set MinLogType Error` reaches the client and raises the client-side forwarding threshold.
- [ ] `clogs set FlushIntervalMs 1000` reaches the client and the client flush interval is restarted (side hook `RestartFlushTimer` fires).
- [ ] Server-only settings (`RateLimitEnabled`, `MaxLogsPerSecond`, `StoreToFile`, `BaseDirectory`, `StoreMode`) are NOT broadcast (or are ignored by the client).
- [ ] No re-broadcast loop (client applying a synced setting does not emit another sync event).
- [ ] Sync works for clients that connect **after** the `clogs set` was issued (either document that late joiners use defaults, or replay current settings on client join/ready).
- [ ] Existing suites pass: `collider ptest clogs-bridge` (server + client), plus a new/updated client test asserting `ClogsBridge:SyncSetting` applies the setting (see task 005 test layout).
- [ ] README documents the settings split and the sync behavior; `clogs status` output is unambiguous about which settings are server-only.
- [ ] Console logs follow `Packages/clogs-bridge/docs/rules.md` (no `[ClogsBridge]` prefix).

## Guidance

### File Locations
- `Packages/clogs-bridge/Server/Commands.lua` — broadcast after successful `SetSetting`.
- `Packages/clogs-bridge/Client/Index.lua` — `Events.SubscribeRemote("ClogsBridge:SyncSetting", ...)`.
- `Packages/clogs-bridge/Client/Tests/*` — client-side test for the sync handler (co-located, per task 005 layout).
- `Packages/clogs-bridge/README.md` — document the split.

### Code Pattern (server broadcast)
```lua
-- Server/Commands.lua, inside HandleSet after success
if ClogsBridge.SetSetting(setting, parsed_value) then
    Console.Log(string.format("clogs: set %s = %s", setting, tostring(parsed_value)))
    if ClogsBridge.IsClientSetting(setting) then
        Events.BroadcastRemote("ClogsBridge:SyncSetting", Reliability.Reliable, {
            name = setting, value = parsed_value,
        })
    end
end
```

### Code Pattern (client apply)
```lua
-- Client/Index.lua
Events.SubscribeRemote("ClogsBridge:SyncSetting", function(payload)
    if type(payload) ~= "table" or type(payload.name) ~= "string" then return end
    ClogsBridge.SetSetting(payload.name, payload.value)
end)
```

### Naming Conventions
- Remote event: `ClogsBridge:SyncSetting`.
- Helper (if added to `Shared/Config.lua`): `ClogsBridge.IsClientSetting(name)` returning true for the client-consumed list.

### Testing Approach
- Live: start server + client, `signals wait --client-ready`, then `server exec "clogs set StackIdentical false"`, then trigger client logs and confirm the server no longer reports `(xN)` stacking. Compare against the `client_lua_run ClogsBridge.SetSetting(...)` baseline.
- Unit: client test subscribes to the sync handler directly and asserts the setting applied (no timing dependence; reuse the synchronous test style from task 005).

## Questions for the Implementer

1. Should the sync be a `BroadcastRemote` on every `clogs set`, or should `SetSetting` itself (shared) always broadcast when called from a context that has server authority? Recommend: keep broadcast in the server command layer (`HandleSet`) to avoid client→server loops and to keep `SetSetting` a pure local mutator.
A: Recommendation
2. What should a client do for a setting name it does not recognize or a value that fails validation? Recommend: rely on `SetSetting`'s existing validation (it warns and returns false), and silently ignore malformed sync payloads.
A: Recommendation
3. Should late-joining clients receive the current settings snapshot (e.g. on `ClogsBridge:SyncSetting` replay at connect), or is documenting "late joiners use defaults" acceptable? Recommend: document defaults for the first iteration; replay can be a follow-up.
A: SyncSetting on this task for late joiners. CallRemote to the player that just joined. (use Ready or Player Spawn event)
4. Is `Enabled` considered client-consumed (it gates both sides) and therefore synced? Recommend: yes — syncing `Enabled` keeps the master switch consistent.
A: yes