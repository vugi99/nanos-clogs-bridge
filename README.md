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
| `MaxLogsPerSecond` | `100` | Max processed logs per player per second |
| `GlobalMaxLogsPerSecond` | `nil` (disabled) | Optional global cap across all players |
| `RateLimitReport` | `false` | Emit per-window rate-limit drop reports to the console (dev mode) |

Raised caps (e.g. `10000` / `50000`) are recommended when running noisy client
test suites (such as `collider`), so forwarded client logs are not dropped.
