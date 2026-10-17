# nanos-clogs-bridge

Configurable client logs bridge for nanos world. Captures client-side log output
(console, script, warnings, errors) and forwards it to the server, where it is
filtered, rate limited, printed to the server console and/or stored to per-client
log files. Built for reliable client log capture during development and testing.

## Settings

All settings default to sensible values and can be changed at runtime via the
`clogs set <setting> <value>` server console command (see `clogs help`).

### Settings split: server-only vs client-consumed

Settings are split into two groups:

| Scope | Settings |
| :--- | :--- |
| **Client-consumed** (synced) | `Enabled`, `MinLogType`, `LogTypes`, `BufferEnabled`, `FlushIntervalMs`, `StackIdentical`, `BufferMaxEntries` |
| **Server-only** | `PrintToConsole`, `StoreToFile`, `BaseDirectory`, `StoreMode`, `RateLimitEnabled`, `MaxLogsPerSecond`, `GlobalMaxLogsPerSecond`, `RateLimitReport` |

`clogs set` (and `clogs start` / `clogs stop`) automatically replicates every
client-consumed setting to all connected clients — no `client_lua_run
ClogsBridge.SetSetting(...)` needed. Clients that join later receive the current
client-consumed snapshot on `Ready`. Server-only settings affect only the
server and are never broadcast; `clogs status` marks them with a `[server-only]`
suffix.

### Persisted overrides (server `Config.toml`)

Settings can be persisted across restarts through the server's `[custom_settings]`
section under a `clogs` table key. Values are validated on startup; invalid keys
are reported once and ignored.

```toml
[custom_settings]
    clogs = { MaxLogsPerSecond = 10000, GlobalMaxLogsPerSecond = 50000 }
```

Any known setting may be overridden this way (e.g. `Enabled`, `MinLogType`,
`StoreToFile`, `FlushIntervalMs`).

### Notable rate-limit settings

| Setting | Default | Description |
| :--- | :--- | :--- |
| `RateLimitEnabled` | `true` | Enable server-side processing rate limit |
| `MaxLogsPerSecond` | `200` | Max processed logs per player per second |
| `GlobalMaxLogsPerSecond` | `nil` (disabled) | Optional global cap across all players |
| `RateLimitReport` | `false` | Emit per-window rate-limit drop reports to the console (dev mode) |

Raised caps (e.g. `10000` / `50000`) are recommended when running noisy client
test suites (such as `collider`), so forwarded client logs are not dropped.

### Temporary overrides are generation-local

`clogs set`, `clogs start` and `clogs stop` change only the current **in-memory
settings generation**. They are not persisted. A package reload (`package reload
clogs-bridge`, `package reload all`) or a server restart re-executes the package
modules and restores package defaults, or the persisted `[custom_settings]`
values, so any console override is silently lost.

Reapply every override **after** a reload and confirm it before a measured run:

```text
package reload clogs-bridge
clogs set MaxLogsPerSecond 20
clogs set RateLimitReport true
clogs status
```

`clogs status` reports the active generation next to the effective rate-limit
values, for example:

```text
RateLimitEnabled=true [server-only] MaxLogsPerSecond=20 [server-only] GlobalMaxLogsPerSecond=nil [server-only] RateLimitReport=true [server-only]
RateLimitWindowMs=1000 [server-only] SettingsGeneration=2 SettingsReason=console-override [server-only]
```

After a reload the same line reads `SettingsGeneration=1` with
`SettingsReason=package-defaults`, which proves the override was reset and must
be reapplied. Explicitly resetting with `ClogsBridge.ResetSettings()` advances the
generation and reports `SettingsReason=reset`.

When `RateLimitReport` is `true`, each non-empty window emits one bounded summary
that labels the limit, window length and settings generation that were active
when that window opened:

```text
Rate limit window: Alex (76561198000000000, ID: 1) processed=5 dropped=25 limit=5 window=1000ms generation=2 reason=console-override.
```

The summary is emitted server-side by the limiter after it has already dropped
the entries, so it never re-enters the client forwarding path. A later settings
change does not relabel a window that opened under the previous limit.

### Settings Lifecycle & Reset API

```lua
---🟨 Shared
---Resets runtime settings back to their default values.
---@return ClogsBridgeSettings settings
local snapshot = ClogsBridge.ResetSettings()
```

- **Local scope**: `ClogsBridge.ResetSettings()` resets in-memory settings within the calling realm (server or client). It does not broadcast to remote peers or reapply persisted `Config.toml` custom settings.
- **Default restoration & optional clearing**: Atomically restores all settings to `ClogsBridge.BuildDefaultSettings()`, clearing previous overrides and resetting optional settings (`MinLogType`, `LogTypes`, `GlobalMaxLogsPerSecond`) to `nil`.
- **Reactive side-effects**:
  - Reconciles client buffer timer hooks: if `BufferEnabled` transitions, appropriate start/stop hooks are invoked; if `FlushIntervalMs` changes while the timer is active, the flush interval is restarted to match the default interval.
  - Returns a fresh snapshot table (`ClogsBridgeSettings`) representing the restored state.

