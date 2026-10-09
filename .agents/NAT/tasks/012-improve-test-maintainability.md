# Task 012: Improve Test Maintainability & Settings Lifecycle

- **Status**: Reviewed

## Title
Improve Test Maintainability & Settings Lifecycle

## Objective
Decouple clogs-bridge test suites from production configuration defaults by introducing a centralized `ClogsBridge.ResetSettings()` API, refactoring tests to configure explicit test-scoped limits rather than mirroring production defaults, and asserting invariant behavior rather than hardcoded literals.

## Functional Specifications

### 1. `ClogsBridge.ResetSettings()` API in `Shared/Config.lua`
- Add a shared public function `ClogsBridge.ResetSettings()` that resets the in-memory settings table to a fresh table created by `ClogsBridge.BuildDefaultSettings()`.
- Ensure any reactive side-effects required on reset (e.g., restarting flush timers or updating buffer hooks if necessary) are handled cleanly.
```lua
---🟨 Shared
---Resets runtime settings back to their default values.
---@return ClogsBridgeSettings settings
function ClogsBridge.ResetSettings()
```

### 2. Standardized Teardown in Test Suites
- Replace repetitive, brittle manual setting restorations (such as `ClogsBridge.SetSetting("MaxLogsPerSecond", 200)` or custom `RestoreState()` functions) across:
  - `Server/Tests/RateLimitTests.lua`
  - `Server/Tests/ConfigTests.lua`
  - `Server/Tests/CommandTests.lua`
  - `Client/Tests/SettingsSyncTests.lua`
  - `Client/Tests/BufferTests.lua`
- Each test suite or helper must call `ClogsBridge.ResetSettings()` for state restoration.

### 3. Isolated Test Thresholds in `RateLimitTests.lua`
- Rather than running 200-iteration loops tied to the production default `MaxLogsPerSecond`, `RateLimitTests.lua` helper `ResetLimiter(limit)` should explicitly configure a small, isolated test limit (e.g. `limit or 5` or `10`) when testing rate-limiting semantics (over-the-limit drop, window rollover, warn once per window).
- This decouples test execution and loop bounds from whichever production default is configured, speeding up test runs and preventing cascading test breakages when default settings change.

### 4. Invariant Assertions Over Hardcoded Constants
- In `Client/Tests/SettingsSyncTests.lua`:
  - When verifying server-only settings are not applied to client state, assert that `ClogsBridge.GetSetting("MaxLogsPerSecond")` matches the pre-sync value or `ClogsBridge.BuildDefaultSettings().MaxLogsPerSecond`, rather than hardcoding a magic number.
- In `Server/Tests/ConfigTests.lua`:
  - Verify `ClogsBridge.GetSettings()` matches `ClogsBridge.BuildDefaultSettings()` as a table / key invariant.
  - In custom settings application tests, tear down via `ClogsBridge.ResetSettings()` instead of manual key resets.

## Acceptance Criteria
- [ ] Happy path: `ClogsBridge.ResetSettings()` resets in-memory configuration to `BuildDefaultSettings()` on both server and client.
- [ ] Test isolation: `RateLimitTests.lua` tests rate-limiting mechanisms using small, explicit test-scoped limits without relying on production default `MaxLogsPerSecond`.
- [ ] No hardcoded config mirrors: Test teardown and sync assertions use `ClogsBridge.ResetSettings()` and invariant checks instead of hardcoded numbers like 200.
- [ ] Test coverage: All Collider tests in `clogs-bridge` pass with 0 errors and 0 skips (`collider ptest clogs-bridge`).
- [ ] Test-first (when applicable): focused tests or assertions verify `ClogsBridge.ResetSettings()` behavior before/alongside refactoring existing suites.
- [ ] Evidence retained (when applicable): test run results verifying the suite passes with 0 failures are retained under `.agents/NAT/evidence/tasks/` or `.agents/NAT/evidence/plans/`, indexed in `INDEX.md`, and cited in the task/plan report.
- [ ] Standards compliance: follows package custom rules (`rules.md`), side badges (`---🟨 Shared`, `---🟦 Server`, `---🟧 Client`), and clean LuaLS annotations.

## Guidance
### File Locations
- `Shared/Config.lua` - Add `ClogsBridge.ResetSettings()` and expose in module interface.
- `Server/Tests/RateLimitTests.lua` - Update `ResetLimiter` to set explicit test limits; use smaller loops.
- `Server/Tests/ConfigTests.lua` - Use `ClogsBridge.ResetSettings()` for teardowns; test `ResetSettings()`.
- `Server/Tests/CommandTests.lua` - Clean up manual resets with `ClogsBridge.ResetSettings()`.
- `Client/Tests/SettingsSyncTests.lua` - Replace hardcoded `200` with invariant check; use `ResetSettings()`.
- `Client/Tests/BufferTests.lua` - Standardize `RestoreState` to call `ClogsBridge.ResetSettings()`.

### Code Pattern
```lua
---🟨 Shared
---Resets runtime settings back to their default values.
---@return ClogsBridgeSettings settings
function ClogsBridge.ResetSettings()
    settings = ClogsBridge.BuildDefaultSettings()
    if ClogsBridge.RestartFlushTimer then
        ClogsBridge.RestartFlushTimer()
    end
    return ClogsBridge.GetSettings()
end
```

## Questions for the Implementer
None
