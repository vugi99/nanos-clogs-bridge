# Implementation Plan: Package Foundation, Shared Config & LogType Filtering

## Task Reference
- **Task File**: `.agents/NAT/tasks/001-package-foundation-shared-config.md`
- **Task Number**: 001
- **Priority**: High

## Questions and Recommendations

All implementer questions have been answered in the task file. Decisions locked in:

| # | Question | Decision |
| :--- | :--- | :--- |
| 1 | `ShouldForward` fail-open or fail-closed when no min type | **Fail-open** (`return true`) |
| 2 | Severity ordering | **Ties allowed**: `Verbose` < `Debug` < `Display` < `Scripting` < `Chat` < `WebUI` < `Success` < `{Warning, ScriptingWarn}` < `{Error, ScriptingError}` < `Fatal` |
| 3 | `SetSetting` type-mismatch behavior | **Log a warning** (and return `false`) |
| 4 | Bulk setter | **Add `SetSettings(partial_table)`** so external packages can configure in one call |
| 5 | `GetSettings` copy depth | **Shallow copy** (clone only the top-level table; `LogTypes` list is copied by reference) |

### Important Questions (resolved)
- Severity must support **ties** (equal severity index) — `LogTypeSeverity` returns the same integer for `Warning` and `ScriptingWarn`, and for `Error` and `ScriptingError`. Filtering uses `>=`, so ties are both accepted/rejected together.

### Nice-to-have (assumptions made)
- `SetSettings(partial_table)` returns `{ success = boolean, rejected = string[] }` so callers can see which keys failed validation.

## Prerequisites
- [x] Task 001 ticket reviewed (answers present)
- [x] `.agents/NAT/rules.md` read (no `[ClogsBridge]` prefix; re-entrancy; authoritative identity)
- [x] Nanos API verified: `Package.Export`, `Package.Require`, `LogType` enum, `Client.GetLogLevel` (returns integer)
- [ ] `collider` package available for tests (`collider ptest clogs-bridge`)

## Implementation Steps

### Step 1: Create Package Structure & `Package.toml`
**Goal**: Establish the package skeleton.
**Files**: `Package.toml`, `Server/Index.lua`, `Client/Index.lua`, `Shared/Index.lua`, `Shared/Config.lua`, `Shared/LogType.lua`, `Tests/Server/ConfigTests.lua`, `Tests/Server/FilterTests.lua`
**Actions**:
1. Create `Package.toml` mirroring the collider format:
```toml
[meta]
    title =                 "clogs-bridge"
    author =                "vugi99"
    version =               "0.1.0"

[script]
    force_no_map_package =  false
    auto_cleanup =          true
    load_level_entities =   false
    compatibility_version = "1.146"
    packages_requirements = [

    ]
    assets_requirements = [

    ]
    compatible_game_modes = [

    ]
```
2. Create empty `Server/Index.lua` and `Client/Index.lua` placeholders (wired in tasks 003/004 and 002).
**Verification**: `ls Packages/clogs-bridge` shows the full tree; `package reload all` loads without error.

### Step 2: `Shared/Config.lua` — Settings Model & Accessors
**Goal**: Implement the settings instance and accessors.
**Files**: `Shared/Config.lua`
**Actions**:
1. Declare the settings class and mutable instance:
```lua
---🟨 Shared
---Runtime settings for the bridge.
---@class ClogsBridgeSettings
---@field Enabled boolean Master switch (default true)
---@field PrintToConsole boolean Print received logs to server console (default true)
---@field StoreToFile boolean Write received logs to per-client files (default true)
---@field BaseDirectory string Root directory for log files (default "clogs")
---@field MinLogType string|nil Minimum log type forwarded; resolved on the client when nil
---@field LogTypes string[]|nil Explicit set of log types to forward
local ClogsBridgeSettings = {}

local settings = {}
```
2. Implement defaults, accessors, bulk setter:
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

local function IsBooleanSetting(name)
    return name == "Enabled" or name == "PrintToConsole" or name == "StoreToFile"
end

---🟨 Shared
---Overrides a single setting by name. Rejects unknown names and invalid types.
---@param name string
---@param value any
---@return boolean success
function ClogsBridge.SetSetting(name, value)
    if settings[name] == nil then
        Console.Warn(string.format("ClogsBridge: unknown setting '%s'", name))
        return false
    end
    if IsBooleanSetting(name) and type(value) ~= "boolean" then
        Console.Warn(string.format("ClogsBridge: setting '%s' expects a boolean", name))
        return false
    end
    if name == "BaseDirectory" and type(value) ~= "string" then
        Console.Warn(string.format("ClogsBridge: setting 'BaseDirectory' expects a string", name))
        return false
    end
    settings[name] = value
    return true
end

---🟨 Shared
---Bulk-set multiple settings. Returns rejected keys.
---@param partial table<string, any>
---@return table result { success = boolean, rejected = string[] }
function ClogsBridge.SetSettings(partial)
    local rejected = {}
    for name, value in pairs(partial) do
        if not ClogsBridge.SetSetting(name, value) then
            table.insert(rejected, name)
        end
    end
    return { success = (#rejected == 0), rejected = rejected }
end

---🟨 Shared
---Returns a shallow copy of the current settings.
---@return ClogsBridgeSettings settings
function ClogsBridge.GetSettings()
    local copy = {}
    for k, v in pairs(settings) do copy[k] = v end
    return copy
end

---🟨 Shared
---Reads a single setting by name.
---@param name string
---@return any value
function ClogsBridge.GetSetting(name)
    return settings[name]
end

---🟨 Shared
function ClogsBridge.SetEnabled(enabled)
    return ClogsBridge.SetSetting("Enabled", enabled)
end

---🟨 Shared
---@return boolean enabled
function ClogsBridge.IsEnabled()
    return settings.Enabled == true
end
```
3. Initialize `settings = ClogsBridge.BuildDefaultSettings()` at module load.
**Verification**: manual `lua_run` checks, plus `ConfigTests` (Step 4).

### Step 3: `Shared/LogType.lua` — Severity & Filtering (pure)
**Goal**: Implement LogType name/severity mapping and pure `ShouldForward`.
**Files**: `Shared/LogType.lua`
**Actions**:
1. Define name table and severity table (ties supported):
```lua
---🟨 Shared
---@alias ClogsLogType
---| `"Display"` | `"Warning"` | `"Error"` | `"Debug"` | `"Verbose"`
---| `"Scripting"` | `"ScriptingWarn"` | `"ScriptingError"`
---| `"Chat"` | `"WebUI"` | `"Success"` | `"Fatal"`

local LOG_TYPE_NAMES = {
    [LogType.Display] = "Display",
    [LogType.Warning] = "Warning",
    [LogType.Error] = "Error",
    [LogType.Debug] = "Debug",
    [LogType.Verbose] = "Verbose",
    [LogType.Scripting] = "Scripting",
    [LogType.ScriptingWarn] = "ScriptingWarn",
    [LogType.ScriptingError] = "ScriptingError",
    [LogType.Chat] = "Chat",
    [LogType.WebUI] = "WebUI",
    [LogType.Success] = "Success",
    [LogType.Fatal] = "Fatal",
}

-- Ties share the same severity index
local LOG_TYPE_SEVERITY = {
    Verbose = 1, Debug = 2, Display = 3, Scripting = 4,
    Chat = 5, WebUI = 6, Success = 7,
    Warning = 8, ScriptingWarn = 8,
    Error = 9, ScriptingError = 9,
    Fatal = 10,
}
```
2. Implement pure helpers:
```lua
---🟨 Shared
---@param log_type LogType
---@return string name
function ClogsBridge.LogTypeName(log_type)
    return LOG_TYPE_NAMES[log_type] or "Display"
end

---🟨 Shared
---@param log_type string|LogType
---@return integer severity
function ClogsBridge.LogTypeSeverity(log_type)
    local name = type(log_type) == "string" and log_type or LOG_TYPE_NAMES[log_type]
    return LOG_TYPE_SEVERITY[name] or 1
end

---🟨 Shared
---@param log_type string|LogType
---@param log_types string[]
---@return boolean present
function ClogsBridge.LogTypeInSet(log_type, log_types)
    local name = type(log_type) == "string" and log_type or LOG_TYPE_NAMES[log_type]
    for _, n in ipairs(log_types) do
        if n == name then return true end
    end
    return false
end

---🟨 Shared
---Pure forwarding decision (fail-open when no min type is available).
---@param log_type LogType
---@param settings ClogsBridgeSettings
---@param resolved_min_type string|nil
---@return boolean should_forward
function ClogsBridge.ShouldForward(log_type, settings, resolved_min_type)
    if settings.Enabled == false then return false end

    if settings.LogTypes then
        return ClogsBridge.LogTypeInSet(log_type, settings.LogTypes)
    end

    local min_type = settings.MinLogType or resolved_min_type
    if not min_type then return true end -- fail-open

    return ClogsBridge.LogTypeSeverity(log_type) >= ClogsBridge.LogTypeSeverity(min_type)
end
```
**Verification**: `FilterTests` (Step 4).

### Step 4: `Shared/Index.lua` + Assembly & Export
**Goal**: Assemble and export the `ClogsBridge` table.
**Files**: `Shared/Index.lua`
**Actions**:
```lua
ClogsBridge = {}

Package.Require("Shared/Config.lua")
Package.Require("Shared/LogType.lua")

Package.Export("ClogsBridge", ClogsBridge)
```
Do NOT `Package.Require("Shared/Index.lua")` anywhere (engine auto-loads it).
**Verification**: `package reload all`; `lua_run print(ClogsBridge.IsEnabled())` prints `true`.

### Step 5: Co-located Tests
**Goal**: Server-side collider tests for config and filtering.
**Files**: `Tests/Server/ConfigTests.lua`, `Tests/Server/FilterTests.lua`
**Actions**:
```lua
-- Tests/Server/ConfigTests.lua
Collider.describe("ClogsBridge Config", function()
    Collider.it("returns default settings", function()
        local s = ClogsBridge.GetSettings()
        Collider.expect(s.Enabled).to.equal(true)
        Collider.expect(s.PrintToConsole).to.equal(true)
        Collider.expect(s.StoreToFile).to.equal(true)
        Collider.expect(s.BaseDirectory).to.equal("clogs")
        Collider.expect(s.MinLogType).to.equal(nil)
        Collider.expect(s.LogTypes).to.equal(nil)
    end)

    Collider.it("set/get and boolean false handling", function()
        Collider.expect(ClogsBridge.SetSetting("Enabled", false)).to.equal(true)
        Collider.expect(ClogsBridge.IsEnabled()).to.equal(false)
        Collider.expect(ClogsBridge.GetSetting("Enabled")).to.equal(false)
    end)

    Collider.it("rejects unknown and mistyped settings", function()
        Collider.expect(ClogsBridge.SetSetting("UnknownSetting", 1)).to.equal(false)
        Collider.expect(ClogsBridge.SetSetting("Enabled", "yes")).to.equal(false)
        Collider.expect(ClogsBridge.SetSetting("BaseDirectory", 42)).to.equal(false)
    end)

    Collider.it("bulk setter reports rejected keys", function()
        local result = ClogsBridge.SetSettings({ Enabled = true, Bogus = 1 })
        Collider.expect(result.success).to.equal(false)
        Collider.expect(result.rejected).to.include("Bogus")
    end)
end)
```
```lua
-- Tests/Server/FilterTests.lua
Collider.describe("ClogsBridge LogType filtering", function()
    Collider.it("maps names and severities", function()
        Collider.expect(ClogsBridge.LogTypeName(LogType.Error)).to.equal("Error")
        Collider.expect(ClogsBridge.LogTypeSeverity("Error")).to.equal(9)
        Collider.expect(ClogsBridge.LogTypeSeverity("ScriptingError")).to.equal(9)
        Collider.expect(ClogsBridge.LogTypeSeverity("Warning")).to.equal(8)
        Collider.expect(ClogsBridge.LogTypeSeverity("ScriptingWarn")).to.equal(8)
    end)

    Collider.it("ShouldForward respects Enabled", function()
        local s = ClogsBridge.GetSettings(); s.Enabled = false
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, nil)).to.equal(false)
    end)

    Collider.it("ShouldForward uses LogTypes set", function()
        local s = ClogsBridge.GetSettings(); s.LogTypes = { "Error" }
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, nil)).to.equal(true)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Warning, s, nil)).to.equal(false)
    end)

    Collider.it("ShouldForward threshold with resolved min type", function()
        local s = ClogsBridge.GetSettings(); s.MinLogType = nil
        Collider.expect(ClogsBridge.ShouldForward(LogType.Error, s, "Display")).to.equal(true)
        Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, s, "Display")).to.equal(false)
    end)

    Collider.it("ShouldForward fail-open when no min type", function()
        local s = ClogsBridge.GetSettings(); s.MinLogType = nil
        Collider.expect(ClogsBridge.ShouldForward(LogType.Verbose, s, nil)).to.equal(true)
    end)
end)
```
**Verification**: `collider ptest clogs-bridge` — all green.

## File Changes Summary

### New Files
- `Package.toml` — package metadata
- `Shared/Index.lua` — assembles + exports `ClogsBridge`
- `Shared/Config.lua` — settings model, defaults, accessors, bulk setter
- `Shared/LogType.lua` — LogType name/severity mapping + pure filtering
- `Server/Index.lua` — empty placeholder
- `Client/Index.lua` — empty placeholder
- `Tests/Server/ConfigTests.lua`, `Tests/Server/FilterTests.lua`

### Modified Files
- (none)

## Testing Strategy

### Unit Tests
- `ConfigTests.lua`: defaults, `SetSetting`/`GetSetting`, boolean-false edge, unknown/mistyped rejection, bulk setter.
- `FilterTests.lua`: name/severity mapping incl. ties, `ShouldForward` all branches, fail-open.

### Integration Tests
- Deferred to tasks 002-005 (client wiring + E2E).

### Manual Testing
- `package reload all` then `lua_run` to inspect defaults/accessors.

## Risk Assessment

### Technical Risks
- **Severity ties**: `LogTypeSeverity` returning equal values for tied types is intentional; filtering uses `>=` so tied pairs are always together. Documented to avoid a "bug" misreport.
- **`LogType` enum name resolution**: `LogType.Error` etc. must resolve at runtime (they are engine globals). Verified present in `Enums.json`.

### Dependencies
- `collider`: available (existing package).

## Estimated Time
- **Estimated Time**: 3 hours

## Next Steps
- [x] Questions answered (in task file)
- [x] Decisions incorporated
- [ ] Approve plan and begin `code-task`
