# Implementation Plan: Improve Test Maintainability and Settings Lifecycle

- **Status**: Reviewed

## Task Reference
- **Task File**: [Task 012](../tasks/012-improve-test-maintainability.md)
- **Task Number**: 012
- **Priority**: Medium
- **Created At**: 2026-10-06

## Questions and Recommendations
### Blocking Questions
None.

### Important Questions
1. **Reset scope**: Recommend resetting local in-memory settings to BuildDefaultSettings, without rereading server custom settings or broadcasting to clients. This matches the existing separation between SetSetting and the command-layer sync functions and prevents server test teardown from changing a concurrent client suite. ResetSettings does not reset limiter counters, file storage or log queues; tests retain explicit owned-resource cleanup.
2. **Client timer policy**: Recommend applying buffer enable transitions and interval changes after the complete fresh settings table is installed. Preserve a manually stopped timer when BufferEnabled was already at its default; BufferTests explicitly starts it during teardown. When disabled buffering returns to enabled defaults, use the existing enable hook to start one timer at the final default interval. Repeated reset must not create duplicate timers.
3. **Cleanup mechanism**: Recommend Collider.before/after hooks and small named side-local helpers, with ResetSettings in cleanup even when an assertion fails. Restore mocked globals, captured remote handlers and limiter clocks separately; replacing RestoreState must not discard those responsibilities.

### Nice-to-have Questions
None. No new reset console command or automatic settings replication is needed.

## Prerequisites
- [x] Shared BuildDefaultSettings, SetSetting, GetSetting and GetSettings exist [from task 001 Step 2]; status Done.
- [x] Client buffer timer and enable hooks exist [from task 006 Step 3]; status Done.
- [x] RateLimitResetState clears counters, pending summary timers and the injected clock [from task 007 Step 2]; status Done.
- [x] Settings sync is explicit in the command/server layer [from task 009 Steps 2–4]; status Done.
- [x] RateLimitReport is a setting covered by the existing suites [from task 011 Steps 1 and 4]; status Done.
- [x] Collider exports before/after and executes after hooks after protected test bodies. Source inspected in Collider Shared/Index.lua and Shared/lust_extended.lua.
- No dependency on Collider tasks 036–038: settings comparisons here are acyclic and small, and fixtures manage their own teardown.

## Engine Assumptions and Verification Gates
Relevant local sources: [verified behaviors](../../../../../nanos-docs-ai/verified_engine_behaviors.md), [Timer API](../../../../../nanos-docs-ai/official/api/StaticClasses/Timer.json), [Events API](../../../../../nanos-docs-ai/official/api/StaticClasses/Events.json), [execution model](../../../../../nanos-docs-ai/Context.md), and [communication guide](../../../../../nanos-docs-ai/architecture/client_server_communication.md). Read-code-context rules apply: package rules override Passage rules and NAT Lua/security defaults. No WebUI changes are involved.
- **VERIFIED**: Timer callback comes first; same-tick ordering is unspecified and delays quantize to ticks. Deterministic tests inspect timer registration with test doubles rather than infer order from short sleeps.
- **VERIFIED**: Client script caches need package reload to refresh, and remote events are not delivered back to their sender. Reset remains realm-local and sends no remote message.
- **VERIFIED**: Server custom settings reflect startup configuration. Reset to BuildDefaultSettings deliberately does not reapply those overrides.
- **VERIFIED**: LogEntry subscription belongs to Console, not Events. Preserve the existing capture/reentrancy behavior; the package rule's illustrative Events.Subscribe example must not replace the verified working subscription.
- **UNVERIFIED**: Clearing/replacing a running native interval during reset leaves no previously queued callback capable of duplicate buffer forwarding. First verification in Step 2 is a bounded client_lua_run probe through nanos-middleware using marker entries and captured dispatch. Do not infer this native behavior from mocked timer tests.
- Settings table replacement and hook ordering are application logic; no additional engine assumptions are needed.

## Implementation Steps
### Step 1: Add and Run Focused Failing Reset Regressions
**Goal**: Capture the public reset contract before changing settings code.
**Files**: `Server/Tests/ConfigTests.lua`, `Client/Tests/SettingsSyncTests.lua`, `Client/Tests/BufferTests.lua`; extend `Client/Tests/TestHelpers.lua` only where reusable capture/cleanup is necessary.
**Actions**: Add cases that mutate booleans, scalar settings and optional nil-valued settings (LogTypes, MinLogType and GlobalMaxLogsPerSecond), then call ResetSettings and compare every current key with BuildDefaultSettings. Check optional keys individually because nil keys are absent from pairs. Assert the returned snapshot matches defaults and mutating that snapshot does not mutate current scalar settings. Repeat reset after mutation to demonstrate a fresh independent table and removal of stale optional values. Check absent client hooks on the server do not fail and reset emits no settings-sync remote event.
On the client, add deterministic timer/hook tests for an active changed interval, disabled-to-default buffering, repeated reset and a manually stopped timer. Capture SetInterval/ClearInterval and restore originals in all paths; use the real named buffer functions to exercise their state, not an unrelated mock implementation. Ensure cleanup works before ResetSettings exists by a temporary test helper fallback using BuildDefaultSettings and explicit optional nil resets; remove that fallback after the API lands. Keep client files synchronous per Collider's external test rule.
**Verification**: `collider testfile Packages/clogs-bridge/Server/Tests/ConfigTests.lua` fails because ResetSettings is absent. Run focused client files with client_lua_run using Collider.RunTestFile on fully qualified paths. Intended evidence: `012-red-server.log`, `012-red-client.log`. Capture the expected failure without leaving client timers or patched globals behind.

### Step 2: Implement ResetSettings and Reconcile Reactive Hooks
**Goal**: Replace settings atomically and update only the affected local runtime behavior.
**Files**: `Shared/Config.lua`; `Client/Buffer.lua` only if the probe exposes a required timer-lifecycle fix.
**Actions**: Before timer changes, read nanos-middleware and probe the running interval replacement with client_lua_run. Record engine version, original interval, replacement interval, pending marker entries, dispatch count and repeated reset controls. A manually stopped interval must stay stopped unless an actual BufferEnabled transition enables it. If the native callback race exists, resolve it explicitly before claiming lifecycle acceptance.
Implement `ClogsBridge.ResetSettings()` with Shared badge and `---@return ClogsBridgeSettings settings`. Snapshot prior BufferEnabled and FlushIntervalMs; assign `settings = ClogsBridge.BuildDefaultSettings()` once so hooks see a complete default table, including nil optionals. If BufferEnabled changed and OnBufferEnabledChanged exists, call it with the default value. If FlushIntervalMs changed, reconcile the active timer through RestartFlushTimer, avoiding a redundant restart when the enable hook just created the timer at the final interval. If both hooks are absent, perform a plain local reset. Return GetSettings, preserving the existing snapshot API rather than exposing the private table.
Do not implement reset with SetSettings(BuildDefaultSettings()): pairs would omit optional nil defaults and fail to clear previous optional values. Do not emit logs, reset limiter clocks, discard pending buffer entries or reapply persisted settings. Test absence of hooks and repeated calls with directly callable named helper behavior if needed; no new global namespace or protected module import.
**Verification**: Focused reset/table/timer tests pass; the bounded native probe confirms one active interval and no lost or duplicate queued markers. Intended evidence: `012-reset-green-server.log`, `012-reset-green-client.log`, `012-client-timer-probe.log`.

### Step 3: Refactor Server Tests to Explicit Independent Fixtures
**Goal**: Remove production-default mirrors and cross-test dependencies.
**Files**: `Server/Tests/RateLimitTests.lua`, `Server/Tests/ConfigTests.lua`, `Server/Tests/CommandTests.lua`.
**Actions**: Introduce named before/after helpers using ResetSettings. In limiter teardown call RateLimitResetState to clear pending summary timers and clock, then ResetSettings. Implement ResetLimiter(limit) with a small explicit default such as 5, reset now_ms for each case, install the mocked clock and set every policy used by that case. Bound threshold loops by this test limit and use small explicit over-limit counts. Disabled-rate-limit cases only need modest limit-plus-extra iterations. Give the global-cap case per-player headroom explicitly so the new small default does not change which cap it tests. Preserve window rollover, once-per-window warnings, remote handler drops and opt-in RateLimitReport coverage.
Replace the ConfigTests default literal list with defaults/table-key invariants and nil checks. Keep literal values that are intentional validation inputs or custom overrides. The current invalid-custom-settings test expects 10000 from the preceding test: set its own starting value and compare its before/after invariant. Custom-setting tests reset all settings afterwards, including GlobalMaxLogsPerSecond. CommandTests retains CaptureBroadcast/CaptureRemote cleanup, but uses local ResetSettings for restoration instead of restorative commands that broadcast to clients. Each case establishes its required Enabled/policy values before invoking the command.
Use Collider.after or a protected synchronous fixture wrapper so assertion failure cannot skip cleanup. Avoid assigning the result of ResetSettings as a long-lived production config cache.
**Verification**: Run each server file individually, then in the normal package suite. Assert behavior with test limits 3 and 7 in meaningful boundary cases, and temporarily vary MaxLogsPerSecond's default in a captured BuildDefaultSettings test seam to verify the fixtures remain independent; restore that seam in all paths. No suite should depend on a preceding file/test's mutation. Intended evidence: `012-server-fixtures-green.log`, `012-default-independence.log`.

### Step 4: Refactor Client Tests and Preserve Safe Teardown
**Goal**: Restore settings without default mirrors or accidental live log forwarding.
**Files**: `Client/Tests/SettingsSyncTests.lua`, `Client/Tests/BufferTests.lua`, `Client/Tests/TestHelpers.lua` where necessary.
**Actions**: Replace setting-by-setting RestoreState bodies with ResetSettings and explicit resource cleanup. In settings-sync tests compare server-only keys to their pre-sync values; in reset assertions compare defaults dynamically. Preserve malformed/unknown payload cases and warning captures. Configure every buffering behavior tested (stacking, capacity, enablement and interval) explicitly rather than relying on a production default.
Drain synthetic queued entries and stop the timer under WithCapturedCallRemote before restoring dispatch; StopFlushTimer flushes pending entries, so an uncaptured cleanup can leak test markers into the real server session. Reset local settings after owned queue cleanup; explicitly call StartFlushTimer when the suite requires restored live buffering. Restore timer mocks before restarting real intervals. Apply after hooks to recover state even after failures and keep all external nested client tests synchronous. Capture client warnings so deferred LogEntry cannot pollute storage tests. Preserve existing capture helpers rather than duplicating them across files.
**Verification**: Focused client suites pass individually and as part of clogs-bridge ptest, with no queued synthetic markers or duplicate intervals after completion. Direct cleanup-helper checks exercise failure cleanup without adding intentional failures to the full-suite totals. Intended evidence: `012-client-fixtures-green.log`.

### Step 5: Complete Regression, Documentation and Evidence
**Goal**: Meet zero-error/zero-skip acceptance on the real server and client.
**Files**: `README.md` API/settings section, touched Lua/tests and plan execution report.
**Actions**: Document ResetSettings's return value, local scope, default restoration, optional nil clearing and buffer/timer side effects. Distinguish local defaults from persisted server overrides and explicit settings replication. Search the five scoped suites for manual production-default restorations; retain only deliberate test inputs. Run focused suites and `collider ptest clogs-bridge` twice with at least one connected, ready real client. Use `package reload all` after edits to refresh cached client files and ensure any server custom settings used for the run are recorded. Inspect both server/client logs and emitted JSON: require 0 errors and 0 skips and evidence that client/shared suites actually executed. A no-client run is a server check, not completion of this criterion.
Run `npx nanos-lint check .` from clogs-bridge. Store observed logs/JSON under the owning plan's evidence directory and update its local index; preserve red captures separately. Update task/plan execution status only after the corresponding implementation and acceptance work, then synchronize the configured project board.
**Verification**: Two complete runs pass without order-dependent settings/timer/clock leaks, lint passes, and README accurately describes observed behavior. Intended evidence: `012-suite-first.log`, `012-suite-repeat.log`, `012-report.json`, `012-lint.log`. No screenshots are needed for these configuration/console tests.

## File Changes Summary
### New Files
None required; extend existing suites and capture helpers.
### Modified Files
- `Shared/Config.lua`: public local ResetSettings and reactive reconciliation.
- `Server/Tests/RateLimitTests.lua`, `ConfigTests.lua`, `CommandTests.lua`: explicit limits, independent setup and ResetSettings teardown.
- `Client/Tests/SettingsSyncTests.lua`, `BufferTests.lua`, optional `TestHelpers.lua`: invariants and cleanup that cannot forward synthetic entries.
- `README.md`: reset API contract.
- `Client/Buffer.lua`: only if the native timer probe demonstrates a lifecycle correction is necessary.

## Testing Strategy
Persistent Collider tests and TDD are enabled. Capture focused red outcomes first; then pass the same regressions before refactoring the remaining suites. Use injected clock and captured dispatch/timer calls for deterministic tests, plus a bounded live client timer probe for native cancellation behavior. Run existing suites on both sides, including real client completion, and Lua lint after implementation. Do not depend on task 036 isolation to hide missing cleanup, assert exact suite pass counts, or describe skipped client checks as passed.

## Risk Assessment
- **Medium — stale timer behavior**: Reconcile hooks after atomic replacement and probe active interval cancellation.
- **Medium — failed assertions bypass teardown**: Use existing Collider after hooks and retain separate resource/mock cleanup.
- **Medium — live side effects from cleanup**: Drain client queues under capture and keep reset local; preserve limiter timer/clock cleanup.
- **Low — optional values survive reset**: Replace the private table rather than bulk-applying defaults, and test nil optionals explicitly.
- **Low — tests still depend on preceding tests**: Establish explicit settings/clock per case and verify individual/repeated suite execution.

## Estimated Time
- **Estimated Time**: 3–5 hours including focused regressions, client timer probe and full two-sided verification.

## Implementation Notes
- **Historical Test Summary**: The structured first-run JSON records 110 passes (74 server + 36 client); its preserved text log says 108 (72 + 36). The preserved repeat log also says 108, and no JSON report for that repeat is archived. These original captures remain unchanged, and no corrected count is claimed for that historical repeat. Review 003 independently reran the package twice on Nanos 1.158.2; both runs reported 110 passes (74 server + 36 client), 0 errors, and 0 skips ([first run](../evidence/reviews/tasks/003-suite-first.log), [repeat](../evidence/reviews/tasks/003-suite-repeat.log)).
- **Evidence**:
  - Pre-implementation server failure: [012-red-server.log](../evidence/plans/012-red-server.log), [012-red-server.json](../evidence/plans/012-red-server.json)
  - Pre-implementation client failure: [012-red-client.log](../evidence/plans/012-red-client.log)
  - Client timer interval probe: [012-client-timer-probe.log](../evidence/plans/012-client-timer-probe.log)
  - Reset implementation green server: [012-reset-green-server.log](../evidence/plans/012-reset-green-server.log)
  - Reset implementation green client: [012-reset-green-client.log](../evidence/plans/012-reset-green-client.log)
  - Decoupled server tests green: [012-server-fixtures-green.log](../evidence/plans/012-server-fixtures-green.log)
  - Default independence verification: [012-default-independence.log](../evidence/plans/012-default-independence.log)
  - Decoupled client tests green: [012-client-fixtures-green.log](../evidence/plans/012-client-fixtures-green.log)
  - Full suite first run: [012-suite-first.log](../evidence/plans/012-suite-first.log)
  - Full suite report: [012-report.json](../evidence/plans/012-report.json)
  - Full suite repeat run: [012-suite-repeat.log](../evidence/plans/012-suite-repeat.log)
  - Linter verification: [012-lint.log](../evidence/plans/012-lint.log)
- **Tool Workarounds & Deviations**: None. Used `nanos-lint` with baseline for existing pre-task warnings.
- **Timer Evidence**: The original 2026-10-08 Nanos 1.157.1 probe created and cleared intervals synchronously and observed `pending=0, dispatched=0`; it did not observe a callback tick and cannot establish trailing-callback behavior. The bounded 2026-10-10 Nanos 1.158.2 probe recorded five ticks, two registrations, the old interval invalid and the replacement valid, and each queued marker dispatched once ([probe script](../evidence/reviews/tasks/003-native-timer-probe.lua), [capture](../evidence/reviews/tasks/003-native-timer-probe.log)). This covers the observed reset sequence only; it does not certify every callback ordering or general timer race.

## Execution Report
- **Execution Context**: Real dedicated server and lightweight client session on Nanos World 1.157.1, 2026-10-08.

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Step 1: Red regressions | `collider testfile .../ConfigTests.lua`, `client_lua_run .../BufferTests.lua` | Expected failure on missing `ResetSettings` API | [012-red-server.log](../evidence/plans/012-red-server.log), [012-red-server.json](../evidence/plans/012-red-server.json), [012-red-client.log](../evidence/plans/012-red-client.log) | None |
| Step 2: Implement ResetSettings & Probe | Live client probe via `client_lua_run 1`; verify server/client green | The historical 1.157.1 capture observed only synchronous interval registration and clearing; it did not observe callbacks. A later bounded 1.158.2 probe observed five ticks, two registrations, one valid replacement interval and each marker once | [012-client-timer-probe.log](../evidence/plans/012-client-timer-probe.log), [012-reset-green-server.log](../evidence/plans/012-reset-green-server.log), [012-reset-green-client.log](../evidence/plans/012-reset-green-client.log), [003-native-timer-probe.lua](../evidence/reviews/tasks/003-native-timer-probe.lua), [003-native-timer-probe.log](../evidence/reviews/tasks/003-native-timer-probe.log) | Bounded observation on one client; does not certify every possible tick ordering or general timer race |
| Step 3: Server fixtures refactor | Refactor `RateLimitTests`, `ConfigTests`, `CommandTests`; run with altered default | All server suites pass; independent of production default `MaxLogsPerSecond` | [012-server-fixtures-green.log](../evidence/plans/012-server-fixtures-green.log), [012-default-independence.log](../evidence/plans/012-default-independence.log) | None |
| Step 4: Client fixtures refactor | Refactor `SettingsSyncTests`, `BufferTests` with `SafeDrainAndStop` and `ResetSettings` | Client suites pass with 0 errors, no leaked markers | [012-client-fixtures-green.log](../evidence/plans/012-client-fixtures-green.log) | None |
| Step 5: Full suite & lint | `collider ptest clogs-bridge` (2 runs), `npx nanos-lint check .` | The first-run JSON records 110/0/0 (74 server + 36 client); its text log says 108/0/0. The archived repeat log also says 108/0/0, but its JSON is absent. Independent review runs on 1.158.2 reported 110/0/0 twice. Lint reported 0 errors | [012-suite-first.log](../evidence/plans/012-suite-first.log), [012-report.json](../evidence/plans/012-report.json), [012-suite-repeat.log](../evidence/plans/012-suite-repeat.log), [012-lint.log](../evidence/plans/012-lint.log), [003-suite-first.log](../evidence/reviews/tasks/003-suite-first.log), [003-suite-repeat.log](../evidence/reviews/tasks/003-suite-repeat.log) | Original captures retained; historical repeat has no archived JSON report |

## Next Steps
- [x] Implement through code-task with focused failing tests first.
- [x] Verify the reset timer lifecycle with the bounded native callback capture cited above.
- [x] Complete both-side acceptance checks and populate observed evidence.
- [x] Review changes via [Task Review 003](../reviews/tasks/003-improve-test-maintainability.md); remediation is recorded there.
