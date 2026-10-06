# Task 001: Package Foundation & Shared Config

## Title
Package Foundation, Shared Config & LogType Filtering

## Objective
Bootstrap the `clogs-bridge` package structure and implement the shared foundation: `Package.toml`, the `ClogsBridge` global table, the settings model with accessors, and the pure LogType severity/filtering helpers. This task is the base every other task depends on.

## Functional Specifications

### 1. Package Structure
Create the package skeleton (see `create-package-structure` conventions):

```
Packages/clogs-bridge/
├── Package.toml
├── Server/
│   └── Index.lua          # empty placeholder (wired in tasks 003/004)
├── Client/
│   └── Index.lua          # empty placeholder (wired in task 002)
├── Shared/
│   ├── Index.lua
│   ├── Config.lua
│   └── LogType.lua
└── Tests/
    └── Server/
        ├── ConfigTests.lua
        └── FilterTests.lua
```

### 2. `Package.toml`
- Name `clogs-bridge`, correct version, no required packages, `auto_cleanup = true`.

### 3. `Shared/Config.lua` — Settings Model
Define the settings table and accessors. The module holds a single mutable `settings` instance initialized from `BuildDefaultSettings()`.

```lua
---🟨 Shared
---Runtime settings for the bridge.
---@class ClogsBridgeSettings
---@field Enabled boolean Master switch (default true)
---@field PrintToConsole boolean Print received logs to server console (default true)
---@field StoreToFile boolean Write received logs to per-client files (default true)
---@field BaseDirectory string Root directory for log files (default "clogs")
---@field MinLogType string|nil Minimum log type forwarded; resolved on the client when nil (default nil)
---@field LogTypes string[]|nil Explicit set of log types to forward; overrides MinLogType when set (default nil)
local ClogsBridgeSettings = {}
```

```lua
---🟨 Shared
---Builds the default settings table.
---@return ClogsBridgeSettings settings
function ClogsBridge.BuildDefaultSettings()
    return {
        Enabled = true,
        PrintToConsole = true,
        StoreToFile = true,
        BaseDirectory = "clogs",
        MinLogType = nil,
        LogTypes = nil,
    }
end

---🟨 Shared
---Returns a shallow copy of the current settings table.
---@return ClogsBridgeSettings settings
function ClogsBridge.GetSettings() end

---🟨 Shared
---Overrides a single setting by name. Rejects unknown names.
---@param name string Setting name (e.g. "Enabled", "MinLogType", "BaseDirectory")
---@param value any New value
---@return boolean success
function ClogsBridge.SetSetting(name, value) end

---🟨 Shared
---Reads a single setting by name.
---@param name string
---@return any value
function ClogsBridge.GetSetting(name) end

---🟨 Shared
---Shortcut to enable/disable the whole bridge.
---@param enabled boolean
function ClogsBridge.SetEnabled(enabled) end

---🟨 Shared
---Returns whether the bridge is currently enabled.
---@return boolean enabled
function ClogsBridge.IsEnabled() end
```

- `SetSetting` must reject unknown setting names (returns `false`) and validate value types (e.g. `Enabled`/`PrintToConsole`/`StoreToFile` must be boolean; `BaseDirectory` must be a string).
- Follow the boolean-default rule: use explicit `nil` checks, not `or true`/`or false` short-circuits.

### 4. `Shared/LogType.lua` — Severity & Filtering (pure functions)
Map engine `LogType` enum values to canonical names and an ordered severity, and provide pure filter helpers.

```lua
---🟨 Shared
---Canonical log type names matching the engine LogType enum.
---@alias ClogsLogType
---| `"Display"` | `"Warning"` | `"Error"` | `"Debug"` | `"Verbose"`
---| `"Scripting"` | `"ScriptingWarn"` | `"ScriptingError"`
---| `"Chat"` | `"WebUI"` | `"Success"` | `"Fatal"`
```

Ordered severity (lowest → highest):
`Verbose` < `Debug` < `Display` < `Scripting` < `Chat` < `WebUI` < `Success` < `Warning` < `ScriptingWarn` < `Error` < `ScriptingError` < `Fatal`

```lua
---🟨 Shared
---Converts an engine LogType enum value (integer) to a canonical name.
---@param log_type LogType Engine log type
---@return string name Canonical name
function ClogsBridge.LogTypeName(log_type) end

---🟨 Shared
---Returns the ordered severity index for a canonical name or engine value.
---@param log_type string|LogType Canonical name or engine LogType value
---@return integer severity
function ClogsBridge.LogTypeSeverity(log_type) end

---🟨 Shared
---Returns true if the given type is in the explicit set.
---@param log_type string|LogType
---@param log_types string[] Explicit type set
---@return boolean present
function ClogsBridge.LogTypeInSet(log_type, log_types) end

---🟨 Shared
---Pure decision for whether a log should be forwarded.
---@param log_type LogType Engine log type
---@param settings ClogsBridgeSettings Current settings
---@param resolved_min_type string|nil Client-resolved minimum type (nil when client could not resolve)
---@return boolean should_forward
function ClogsBridge.ShouldForward(log_type, settings, resolved_min_type) end
```

`ShouldForward` rules:
1. If `settings.Enabled` is `false`, return `false`.
2. If `settings.LogTypes` is non-nil, return `LogTypeInSet(log_type, settings.LogTypes)`.
3. Otherwise, if `settings.MinLogType` is non-nil, use it; else use `resolved_min_type`. If neither is available, return `true` (fail-open default) — document this decision.
4. Return `LogTypeSeverity(log_type) >= LogTypeSeverity(min_type)`.

Note: `ShouldForward` must be pure (no `Client.GetLogLevel()` calls inside). The client resolves `resolved_min_type` in task 002.

### 5. `Shared/Index.lua`
Require `Config.lua` and `LogType.lua`, assemble `ClogsBridge`, export it:

```lua
ClogsBridge = {}
Package.Require("Shared/Config.lua")
Package.Require("Shared/LogType.lua")
Package.Export("ClogsBridge", ClogsBridge)
```

> [!IMPORTANT]
> `Shared/Index.lua` is auto-loaded by the engine. Do NOT `Package.Require("Shared/Index.lua")` anywhere.

## Acceptance Criteria
- [ ] `Package.toml` exists with name `clogs-bridge` and no required packages.
- [ ] `ClogsBridge.GetSettings()` returns a table with `Enabled`, `PrintToConsole`, `StoreToFile`, `BaseDirectory`, `MinLogType`, `LogTypes` defaults.
- [ ] `ClogsBridge.SetSetting("Enabled", false)` returns `true`; `IsEnabled()` returns `false` afterwards.
- [ ] `ClogsBridge.SetSetting("UnknownSetting", 1)` returns `false` and changes nothing.
- [ ] `SetSetting` rejects a non-boolean value for `Enabled` (returns `false`).
- [ ] `LogTypeName`/`LogTypeSeverity` map all 12 `LogType` enum values correctly and consistently.
- [ ] `ShouldForward` returns `false` when `Enabled` is `false` regardless of other settings.
- [ ] `ShouldForward` uses `LogTypes` set membership when `LogTypes` is set, ignoring `MinLogType`.
- [ ] `ShouldForward` uses threshold comparison when only `MinLogType`/`resolved_min_type` is available.
- [ ] `Tests/Server/ConfigTests.lua` and `Tests/Server/FilterTests.lua` pass under collider (settings defaults/accessors/validation + all `ShouldForward` branches and severity mappings).

## Guidance

### File Locations
- `Package.toml`, `Shared/Index.lua`, `Shared/Config.lua`, `Shared/LogType.lua`
- `Server/Index.lua`, `Client/Index.lua` (empty placeholders)
- `Tests/Server/ConfigTests.lua`, `Tests/Server/FilterTests.lua`

### Code Patterns
- Store the mutable `settings` instance as a module-local in `Config.lua`; expose only accessors.
- Use `string.format` for any constructed messages.
- Do NOT prefix console output with `[ClogsBridge]` (see `.agents/NAT/rules.md`).

### Naming Conventions
- Global table: `ClogsBridge`; functions `PascalCase`; locals `snake_case`; files `PascalCase.lua`.

### Testing Approach
- Use collider server-side tests. Config tests exercise defaults, accessors, validation and boolean edge cases (`false` vs `nil`). Filter tests cover the severity table and every `ShouldForward` branch with a mocked `resolved_min_type`.

## Questions for the Implementer
1. Should `ShouldForward` fail-open (`return true`) or fail-closed (`return false`) when no min-type can be resolved? (Spec proposes fail-open; confirm.)
A: fail-open
2. Is the proposed severity ordering (Verbose lowest, Fatal highest) acceptable, or should `Display`/`Scripting` be ordered differently for the default client-console filter?
A: Ordering is incorrect, some types are at the same level (like Error and ScriptingError)
Log levels in Config.toml: (1) normal, (2) debug or (3) verbose possible
Ordering to do: 
`Verbose` < `Debug` < `Display` < `Scripting` < `Chat` < `WebUI` < `Success` < `Warning`, `ScriptingWarn` < `Error`, `ScriptingError` < `Fatal`
3. Should `SetSetting` silently ignore type mismatches or also log a warning?
log a warning
4. Do we need a `SetSettings(partial_table)` bulk setter in addition to `SetSetting`, or is per-key enough for now?
bulk setter to so an external package can do everything in 1 call
5. Should `GetSettings()` return a deep or shallow copy? (Shallow proposed; nested `LogTypes` list may need cloning.)
shallow copy