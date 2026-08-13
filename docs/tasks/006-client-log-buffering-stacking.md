# Task 006: Client Log Buffering & Stacking

## Title
Client Log Buffering & Identical-Log Stacking

## Objective
Replace the immediate per-line forwarding from task 002 with a configurable client-side buffer that batches entries for forwarding, never drops logs, and stacks consecutive identical logs into a single forwarded entry carrying a multiplier count.

## Functional Specifications

### 1. New Settings (extend `Shared/Config.lua` defaults)
Add buffering settings to the settings model (defaults below) so the feature is toggleable via config, API, and command.

```lua
---@field BufferEnabled boolean Buffer logs before forwarding (default true)
---@field FlushIntervalMs integer Periodic flush interval in ms (default 250)
---@field StackIdentical boolean Stack consecutive identical logs with a multiplier (default true)
---@field BufferMaxEntries integer Force a flush when the buffer reaches this size; never drop (default 256)
```

- `BuildDefaultSettings()` gains `BufferEnabled = true`, `FlushIntervalMs = 250`, `StackIdentical = true`, `BufferMaxEntries = 256`.
- `SetSetting` type validation covers the new keys (`BufferEnabled`/`StackIdentical` boolean; `FlushIntervalMs`/`BufferMaxEntries` positive integer).

### 2. Entry Payload: add `Count`
Extend the shared contract so the multiplier survives the round-trip.

```lua
---🟨 Shared
---A single forwarded log entry.
---@class ClogsLogEntry
---@field Text string Log message
---@field Type string Canonical log type name
---@field ClientTime integer Client timestamp of the first occurrence
---@field Count integer Number of stacked identical logs (default 1)
local ClogsLogEntry = {}
```

### 3. `Client/Buffer.lua`
New client module holding the buffer and flush logic.

```lua
---🟧 Client
---Enqueues a log entry into the buffer (stacking if applicable) and returns immediately.
---@param entry ClogsLogEntry Entry with Count = 1
function ClogsBridge.BufferLog(entry) end

---🟧 Client
---Drains the buffer and forwards every queued entry to the server.
function ClogsBridge.FlushBuffer() end

---🟧 Client
---Starts (or restarts) the periodic flush interval.
function ClogsBridge.StartFlushTimer() end

---🟧 Client
---Stops the periodic flush interval and flushes any pending entries.
function ClogsBridge.StopFlushTimer() end
```

#### Stacking
When `StackIdentical` is true and the last buffered entry has the same `Text` and `Type`, increment the last entry's `Count` instead of appending a new entry. Preserve the first occurrence's `ClientTime`.

```lua
local buffer = {}

function ClogsBridge.BufferLog(entry)
    local last = buffer[#buffer]
    if ClogsBridge.GetSetting("StackIdentical") and last
        and last.Text == entry.Text and last.Type == entry.Type then
        last.Count = last.Count + 1
        return
    end
    table.insert(buffer, entry)
end
```

#### Never Drop
If `#buffer >= BufferMaxEntries`, flush immediately before adding the new entry so no log is ever dropped.

#### Flush Timer
- `StartFlushTimer` uses `Timer.SetInterval(ClogsBridge.FlushBuffer, FlushIntervalMs)` and stores the interval id to prevent duplicate intervals.
- Re-read `FlushIntervalMs` on start; changing the setting restarts the timer (or the interval callback re-checks and restarts itself when the value changes).

#### Forwarding
```lua
function ClogsBridge.FlushBuffer()
    if #buffer == 0 then return end

    local to_send = buffer
    buffer = {}

    for _, entry in ipairs(to_send) do
        Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
    end
end
```

### 4. `Client/Index.lua` Integration
- If `BufferEnabled` is true, `HandleLogEntry` enqueues via `BufferLog` instead of calling `Events.CallRemote` directly; otherwise keep immediate forwarding (fallback path preserved).
- Start the flush timer on load; stop and flush on `Package.Subscribe("Unload", ...)`.

```lua
function ClogsBridge.HandleLogEntry(text, log_type)
    if ClogsBridge.IsCapturing() then return end

    local settings = ClogsBridge.GetSettings()
    local min_type = ClogsBridge.ResolveDefaultMinType()
    if not ClogsBridge.ShouldForward(log_type, settings, min_type) then return end

    local entry = {
        Text = text,
        Type = ClogsBridge.LogTypeName(log_type),
        ClientTime = Client.GetTime(),
        Count = 1,
    }

    if settings.BufferEnabled then
        ClogsBridge.BufferLog(entry)
    else
        Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)
    end
end
```

### 5. Multiplier Display (server + shared)
Update the shared line-format helper (task 003's `FormatLogLine`) and the server print/store paths to render the multiplier when `Count > 1`:

```
[<server_time>] [<client_time>] [<type>] <id> <steam_id> <name>: <text> (x<count>)
```

Example: `[1723545600] [1723545598] [Error] 1 76561198000000000 Alex: Something broke (x5)`

- When `Count` is 1, no suffix is emitted.
- `Count` defaults to 1 server-side when absent (backward compatible with entries sent before this task).

### 6. Co-located Tests
- `Tests/Server/BufferTests.lua`: buffer enqueue/stacking/drain behavior (move the pure stacking/format logic into `Shared/` where possible so it is server-testable). Verify stacking increments `Count` only for identical `Text`+`Type`, that non-identical entries append, that `Count` defaults to 1, and that `FormatLogLine` emits `(xN)` only when `Count > 1`.
- Existing `EntryTests`/`FilterTests` extended for the `Count` field and `FormatLogLine` multiplier rendering.

## Acceptance Criteria
- [ ] `BuildDefaultSettings()` includes `BufferEnabled=true`, `FlushIntervalMs=250`, `StackIdentical=true`, `BufferMaxEntries=256`.
- [ ] `SetSetting` validates types for all new keys (rejects non-boolean / non-positive-integer).
- [ ] With `StackIdentical` on, N consecutive identical `Text`+`Type` entries produce a single entry with `Count = N`.
- [ ] Non-identical entries are appended separately (not stacked).
- [ ] The first occurrence `ClientTime` is preserved when stacking.
- [ ] Reaching `BufferMaxEntries` triggers an immediate flush and drops nothing.
- [ ] `FlushBuffer` forwards all queued entries via `Events.CallRemote("ClogsBridge:SubmitLog", Reliability.Reliable, entry)` and resets the buffer.
- [ ] Only one flush interval is ever active; `StopFlushTimer` flushes pending entries and clears the interval.
- [ ] `BufferEnabled=false` restores immediate per-entry forwarding.
- [ ] `FormatLogLine` appends `(xN)` only when `Count > 1`, and omits it when `Count` is 1 or nil.
- [ ] Server-side collider tests (`BufferTests`, extended `EntryTests`/`FilterTests`) pass.

## Guidance

### File Locations
- `Client/Buffer.lua` (new), `Client/Index.lua`, `Client/Capture.lua`
- `Shared/Config.lua` (extend defaults), `Shared/LogType.lua` or `Shared/Format.lua` (line formatting)
- `Server/Index.lua` (multiplier display in `FormatLogLine`)
- `Tests/Server/BufferTests.lua`

### Code Patterns
- Keep buffering/stacking logic pure and in `Shared/` where possible for server-side testability; `Client/Buffer.lua` holds the actual queue + timer.
- Reuse the existing `is_capturing` guard; any bridge logging during flush must be guarded.
- Use `ipairs` for the buffer array; use `string.format` for the multiplier suffix.

### Naming Conventions
- Functions `PascalCase`; locals `snake_case`; new settings keys `PascalCase`.

### Testing Approach
- Pure stacking and format helpers tested server-side via collider; the actual timer/forwarding wire-up verified in task 005 (client-side tests).

## Questions for the Implementer
1. Multiplier format: `(x5)` suffix acceptable, or should the count be a separate field (e.g. `... text [x5]`)?
A: Prefix
2. When stacking, should `ClientTime` reflect the first or last occurrence? (First proposed.)
A: First
3. Should the flush interval be a single global timer, or should `FlushIntervalMs` changes trigger an automatic timer restart?
A: `FlushIntervalMs` changes trigger an automatic timer restart
4. Should `FlushBuffer` be callable manually (exposed in the public API, e.g. `ClogsBridge.Flush()`), or internal-only?
A: Yes
5. When `BufferEnabled` is toggled off at runtime, should any pending buffer be flushed before switching to immediate mode?
A: Yes