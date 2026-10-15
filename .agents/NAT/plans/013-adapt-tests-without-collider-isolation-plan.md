# Implementation Plan: Adapt Logging Fixtures to Shared State

- **Task**: [013](../tasks/013-adapt-tests-without-collider-isolation.md)

- **Created At**: 2026-10-14T21:10:15+00:00

## Task Reference

- **Task File**: [task 013](../tasks/013-adapt-tests-without-collider-isolation.md)
- **Task Number**: 013
- **Priority**: High
- **Status**: Implemented

## Questions and Recommendations

None. Blocking: 0; Important: 0; Nice-to-have: 0. Fixture design follows the ticket and package rules. Runtime availability and unverified engine behavior are execution gates, not unresolved product decisions.

## Prerequisites

- [x] Current Collider shared-state contract and ordinary `ptest` commands are available; no `--isolate`/`-i` or module rollback.
- [x] Apply central NAT settings: Collider, persistent test-first regressions, existing-suite runs, server/client coverage and nanos-lint enabled; sub-agents/parallel source work disabled.
- [x] Preserve completed task 012 settings lifecycle/maintainability helpers [from clogs-bridge task 012 Steps 2–3]. Exact pre-state restoration extends its work; no historical review is reopened. Added nat-tests.json declarations for ptest and focused suites before runtime validation.
- [x] Declare every selected focused/disposable suite in `nat-tests.json`, including required test fixtures, before runtime staging. Helpers/probes must be outside manifest discovery or explicitly excluded without dropping acceptance coverage.
- [x] Preflight the selected source closure with `nat-test-inputs.py`; all 12 declared suites exited 0 after fixture changes. Runtime was standalone and controlled through its retained owner session, not an isolated manager runtime.

## Context and Engine Assumptions

Planning observations and exact source digests: [013-planning-source-audit.md](../evidence/plans/013-planning-source-audit.md). Current declared suite provenance: [013-planning-inputs.json](../evidence/plans/013-planning-inputs.json). The consumer audit is scope evidence, not proof of a runtime failure or repeated-suite acceptance.

- **VERIFIED (source)**: Collider file environments share loaded package tables/caches and native registrations; `Collider.Isolate()` changes fallback lookup only. See Collider README, Shared/Async.lua and Shared/lust_extended.lua. `after` hooks run for test assertion failures/skips; a single failing cleanup hook may prevent later hooks, so an owned cleanup drain must protect each callback.
- **VERIFIED (historical engine evidence)**: Deferred server load/reload APIs and distinct server/client completion, exported environment generation changes, and native inherited-class retention are documented in `nanos-docs-ai/verified_engine_behaviors.md` (1.159.0 and earlier). This evidence has a build/realm scope; package membership or successful API booleans do not certify client readiness.
- **UNVERIFIED (current build)**: Native file/database lifetime, timer/subscription cancellation and native catalog delivery where selected by this task. First verification action before relying on each behavior is a focused live `runner.py exec` probe on the actual engine build and every required realm. Historical build evidence is not current acceptance; probe only the engine behavior required by this task, using disposable owned resources.
- **UNVERIFIED (fixture design)**: A cached allocator/owned factory retains only the intended generation state and preserves unrelated live provider resources. Step 1 captures the actual repeat/failure baseline; subsequent steps verify exact identities and behavioral sentinels before relying on these fixtures.

Local references include native File/Database signatures and the dimension catalog/registration evidence in verified_engine_behaviors.md, as applicable: `nanos-docs-ai/Context.md`, `official/api/StaticClasses/Package.json`, `official/api/StaticClasses/Server.json`, and `verified_engine_behaviors.md`; package rules override Passage project rules and Lua/security/lint defaults. No new engine limitation is asserted by this plan.

## Implementation Steps

### Step 1: Capture the baseline and add focused cleanup regressions

**Goal**: Establish the actual shared-state defect before fixture changes.

**Files**: `Server/Tests/ConfigTests.lua`; listed affected test files; the owned support helper described below; `nat-tests.json`.

**Actions**:

1. Read every manifest-selected test for provider-wide reset, module identity changes, patches, retained definitions, native/remote callbacks, waits and storage. Record resource → owner → disposal boundary; distinguish registration-time setup from execution-time cleanup.
2. Capture current provider/module/function identities and add unrelated owner/registration sentinels. Run the affected file twice immediately and before/after relevant neighboring files. Include deterministic same-second allocation checks rather than waiting for wall time to advance.
3. Add a persistent regression that exercises the real fixture acquisition path, deliberately aborts it by assertion/skip, then verifies cleanup in a follow-up case. Preserve skip sentinel identity; expected failure/skip remains an expected probe result, never a clean full-suite pass. For yielding fixtures, add owned timeout/cancellation cases and verify late callbacks are inert.
4. Run against the unchanged fixture implementation and retain the observed pre-fix failure. If no failure reproduces, retain the honest baseline and only change fixtures for an evidenced ownership gap; do not manufacture red output or assume historical reviews are wrong.
5. Before destructive engine work, execute the current-build live probe described under Engine Assumptions from an outside observer in a disposable runtime. Ordinary baselines cannot retire a production provider or affect peer runtimes.

**Verification**: `collider testfile Packages/clogs-bridge/Server/Tests/ConfigTests.lua` and, for shared/client coverage, the appropriate `collider clientfile Packages/clogs-bridge/<selected-file>`. Dispatch through `python3 nanos-middleware/scripts/runner.py exec "<command>" --wait-for "Testing Session Finished" --timeout 60`; clientfile waits for `Summary:`. Retain `013-baseline.log`, `013-red.log` and copied `013-red-report.json` only when actually observed. Native probes also retain `013-engine-probe-server.log` and `013-engine-probe-client.log`. Missing runtime/client evidence blocks those checks.

### Step 2: Restore actual settings and capture state

**Goal**: Restore actual settings and capture state.

**Files**: `Shared/TestSupport/LoggingFixtures.lua; Server/Tests/{ConfigTests,RateLimitTests,CommandTests}.lua; Client/Tests/{SettingsSyncTests,BufferTests,CaptureTests,TestHelpers}.lua`.

**Actions**: Capture actual settings including optional absent keys and detached LogTypes arrays before setup; initialize deterministic fixture defaults explicitly. Register guaranteed cleanup before mutations and restore every previous value rather than resetting to defaults. Preserve protected warning/remote capture helpers from task 012, adding a cleanup drain only if needed; preserve skip sentinel tables and report each cleanup error without preventing later actions. Snapshot capture enabled/guard and timer running state through supported interfaces; IsCapturing only exposes the guard, not subscription ownership. If state cannot be round-tripped safely through existing APIs, move component coverage to an owned runtime or justify a narrow snapshot/factory seam. Do not erase pending live entries to make an integration fixture clean.

**Verification**: Seed nondefault configuration, run ConfigTests and SettingsSyncTests on their correct realms, force assertion/skip exits, then compare actual restored settings, optional keys, capture subscriptions and unrelated log sentinels. Use explicit `collider testfile Packages/clogs-bridge/<file>` and `clientfile` for applicable realm files, with current-build probes first for UNVERIFIED assumptions. Retain `013-step-2-green.log`, copied `013-step-2-report.json`, and server/client probe captures when needed.

### Step 3: Use owned storage sessions and paths

**Goal**: Use owned storage sessions and paths.

**Files**: `Server/Storage.lua only if a factory seam is necessary; Server/TestSupport/StorageFixtures.lua; Server/Tests/StorageTests.lua; nat-tests.json`.

**Actions**: Storage.lua keeps session_id and write_queue in provider closures; restarting InitSession cannot restore the discarded production session. Refactor the existing storage logic into a narrow NewRuntime(settings, file_provider) factory if no owned construction API exists, leaving the live singleton and public calls delegated to the same logic. Allocate run-owned relative temporary subtrees, session IDs, queues and File handles without changing the live BaseDirectory/session. Register Close on every successful open and close all owned handles before deleting only exact owned files/directories. Preserve the session-ID public format, same-second uniqueness, sanitized paths, sync/async formatting and guarded-open warning tests; do not fake I/O when native File behavior is under test.

**Verification**: First execute a focused runner.py exec native file/close/remove probe for UNVERIFIED current-build file lifetime, on an owned subtree. Run StorageTests twice immediately and inject failure/skip after opening/queuing; production session/output directory/queued traffic remain intact, and fixture files close/remove safely. Use explicit `collider testfile Packages/clogs-bridge/<file>` and `clientfile` for applicable realm files, with current-build probes first for UNVERIFIED assumptions. Retain `013-step-3-green.log`, copied `013-step-3-report.json`, and server/client probe captures when needed.

### Step 4: Own buffers, timers and limiter records

**Goal**: Own buffers, timers and limiter records.

**Files**: `Client/Buffer.lua; Client/Capture.lua only for separately justified seams; Client/Tests/BufferTests.lua; Shared/Tests/BufferTests.lua; Server/Tests/RateLimitTests.lua`.

**Actions**: Prefer the existing Shared buffer constructor for component cases and an owned client timer/buffer runtime for lifecycle simulation. Restore exact previous Timer methods and running/configured state after synthetic timer probes; do not unconditionally start a timer that was stopped before the test. Own subscriptions, entries and limiter identities, removing only those acquired by the fixture. Suppress bridge-originated warnings/forwarding during transitions using the existing guarded capture helpers; no server LogEntry forwarding subscription and no redundant log prefix. Preserve server-derived player identity and safe path rules. Async completion/timeout/cancellation must dispose its own timer and make late callbacks inert without draining unrelated entries.

**Verification**: First run a runner.py exec client timer/capture probe on the recorded build, then failure/skip/timeout/cancellation cases and BufferTests before/after SettingsSyncTests. Require the original timer/capture state and unrelated queued entry behavior to survive. Use explicit `collider testfile Packages/clogs-bridge/<file>` and `clientfile` for applicable realm files, with current-build probes first for UNVERIFIED assumptions. Retain `013-step-4-green.log`, copied `013-step-4-report.json`, and server/client probe captures when needed.

### Step 5: Prove repeatability and complete existing-suite coverage

**Goal**: Meet all task acceptance criteria in the real loaded provider.

**Files**: `Shared/Collider.lua`, `nat-tests.json`, affected regression/support files and `README.md`.

**Actions**: Refresh connected clients once after editing/deleting/renaming Lua files, then wait for actual server/client readiness. Run the complete ordinary suite twice consecutively in the same generation with distinct session IDs, without reload between runs. Record generation/API identity before, between and after runs. Run focused files in both neighboring orders and immediate name/registration repeats. Execute irreversible/native retirement as a separately recorded disposable phase with replacement-generation readiness checks. Keep required native, real SQLite where applicable, and server/client checks; excluding destructive files from ordinary discovery requires explicit equivalent disposable acceptance, not silent skipped coverage.

**Verification**:

```bash
python3 nanos-middleware/scripts/runner.py exec "collider ptest clogs-bridge --session-id clogs-bridge-013-repeat-a" --wait-for "PTEST_SESSION_FINISH id=clogs-bridge-013-repeat-a" --require-outcome complete --timeout 120
python3 nanos-middleware/scripts/runner.py exec "collider ptest clogs-bridge --session-id clogs-bridge-013-repeat-b" --wait-for "PTEST_SESSION_FINISH id=clogs-bridge-013-repeat-b" --require-outcome complete --timeout 120
```

When using a manager runtime, route these operator commands to the explicit owned session rather than a default/peer server. Inspect both copied JSON reports for session ID, outcome, total/server/client errors, failure details, expected client roster and each client status. Explain every skip and confirm selected files/realms executed; a finish marker alone is insufficient. Save `013-repeat-a.log`, `013-repeat-a-report.json`, `013-repeat-b.log`, `013-repeat-b-report.json`, `013-neighbor-order.log`, and `013-disposable-lifecycle-report.json` if that phase applies. Missing engine/client evidence remains blocked.

### Step 6: Validate source and reconcile evidence

**Goal**: Deliver reviewable fixture changes and a precise execution record.

**Files**: Changed Lua, package test documentation, this plan and evidence indexes.

**Actions**: Apply side badges, PascalCase methods/snake_case locals, annotated fixture signatures and package-specific restrictions. Keep test dependencies out of production manifests. Update active commands/ownership documentation and preserve historical review outcomes. Run configured package-root lint with exact dependency provenance. Inspect changed Markdown links and diff whitespace, then map every acceptance criterion to observed results in the Execution Report; do not mark this task Done from planning alone.

**Verification**:

```bash
python3 nanos-agent-tools/scripts/nat-test-inputs.py --package Packages/clogs-bridge --name clogs-bridge --server-root /home/alexa/nanos/paserver --suite ptest
python3 nanos-agent-tools/scripts/nat-lint.py --package Packages/clogs-bridge --name clogs-bridge --evidence Packages/clogs-bridge/.agents/NAT/evidence/plans/013-lint.json
python3 nanos-agent-tools/scripts/nat-evidence-index.py Packages/clogs-bridge/.agents/NAT --kind package --rebuild
python3 nanos-agent-tools/scripts/nat-evidence-index.py Packages/clogs-bridge/.agents/NAT --kind package --check
```

The local nonparallel lint command uses package-relative dependencies and must execute the linter from the target package root. For managed inputs, add `--session-id OWNED_HANDLE --token-env NANOS_MANAGER_TOKEN` to authenticated nat-lint; never substitute canonical dependency sources for frozen staged inputs. Require zero diagnostics. Run working-tree and staged Git whitespace checks excluding only raw evidence .log/.txt files, refresh the configured board and commit verified owned changes under effective Git settings.

## File Changes Summary

### New Files

- Owned fixture support helpers and focused cleanup/repeat regressions described in Steps 1–4; helper directories sit outside test discovery.
- Explicit lifecycle probes/disposable phase declarations where actual provider teardown is required.
- Plan-owned observed logs/reports/provenance under `evidence/plans/`, with exact filenames from the verification steps.

### Modified Files

- `Server/Tests/StorageTests.lua` — migrate the identified fixture boundary or preserve production-backed simulation.
- `Server/Tests/ConfigTests.lua` — migrate the identified fixture boundary or preserve production-backed simulation.
- `Client/Tests/SettingsSyncTests.lua` — migrate the identified fixture boundary or preserve production-backed simulation.
- `Client/Tests/BufferTests.lua` — migrate the identified fixture boundary or preserve production-backed simulation.
- `Client/Tests/TestHelpers.lua` — migrate the identified fixture boundary or preserve production-backed simulation.
- `Server/Storage.lua` — migrate the identified fixture boundary or preserve production-backed simulation.
- `Shared/Config.lua` — migrate the identified fixture boundary or preserve production-backed simulation.
- Other affected manifest-selected tests — same ownership audit and allocator/cleanup rules.
- `Shared/Collider.lua`, `nat-tests.json`, `README.md` — declare coverage and document ordinary/disposable commands as needed.
- Production source changes are limited to a separately justified factory/seam using the existing logic; ordinary fixture work does not authorize broader API redesign.

## Testing Strategy

- **Unit tests**: Assertion/skip cleanup, owned timer/subscription teardown, session uniqueness, file writes and idempotent disposal pass in focused and full suites.
- **Integration tests**: The live Nanos World 1.160.0 / Unreal 5.7.4 server loaded clogs-bridge; a light client became ready and its package-load log entries reached the server through the bridge. Native File operations ran under fixture-owned temporary roots.
- **Existing suites**: Ordinary ptest passed twice consecutively without reload, each with 79 server tests and 44 client tests, 0 errors and 0 skips. Focused neighboring file orders also passed with one connected light client.
- **Manual/in-game verification**: The full graphics client showed an out-of-video-memory dialog. Light mode resolved runtime validation; server and client were gracefully stopped after testing. No visual UI change required screenshots.
- **Evidence**: Baseline, first-corrected attempt, two final ptest reports, focused-order output, runtime status/recovery, cross-side log excerpt, 12 input closures and package lint are indexed below; client display name and Steam ID are redacted in retained copies.

## Risk Assessment

- **Cleanup itself raises**: Drain each owned action independently, retain the primary error/skip identity, report cleanup errors and preserve unrelated resources.
- **Permanent registrations/tombstones accumulate**: Allocate within the loaded generation and supported bounded ID space; inventory retained native classes/definitions, do not clear production state or silently refresh the provider.
- **Lifecycle API returns before connected-client readiness**: Outside observer checks real execution, fresh exports and remote reply on the recorded build; use the disposable boundary and report partial results.
- **Fixture refactor weakens production contracts**: Run the original authority, invalidation, native, durable-storage and transport scenarios against production-backed logic, with real realm checks where required.

## Estimated Time

- **Estimated Time**: 5–8 hours, excluding engine/client availability failures.

## Implementation Notes

Implementation and author verification are complete. Production seams are narrow owned-runtime factories used by tests and delegated live APIs; fixture helpers live outside manifest discovery. Ordinary ptest executed the declared Server/Client/Shared manifest. Two full runs passed with 79 server and 44 client tests each; focused neighboring-order suites also passed. A live light client confirmed the client realm and client-to-server log forwarding on the recorded build.

## Execution Report

- **Execution Context**: 2026-10-14T21:07:53.978054+00:00; package revision `2840b117b6c6695571921bd63eea0e1c6d3bd7bd`; source inspection and local test-input preflight only. No server/client tests or engine probes executed during planning.

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Planning source analysis | Read task, package/project rules, Collider shared-state guidance and listed source files | Identified owned fixture boundaries; runtime defect remains untested | [013-planning-source-audit.md](../evidence/plans/013-planning-source-audit.md) | No runtime result |
| Planning inputs | Initial nat-test-inputs.py planning preflight | The initial planning artifact predates nat-tests.json. During execution, all 12 ptest/focused suite preflights exited 0 after source changes. | [013-planning-inputs.json](../evidence/plans/013-planning-inputs.json), [013-inputs-ptest.json](../evidence/plans/013-inputs-ptest.json), [013-inputs-client-reentrancy.json](../evidence/plans/013-inputs-client-reentrancy.json) | Standalone runtime; no frozen manager inputs |
| Steps 1–6 / acceptance | See verified execution rows below | Fixture ownership, assertion/skip cleanup, repeatability, native File behavior, live client/cross-side path, input provenance, lint, and teardown verified | Evidence linked in execution rows | Independent review remains the next workflow step |
| Baseline and fixture regressions | collider ptest clogs-bridge --session-id clogs-bridge-013-baseline-a; repeat with baseline-b | Before the implementation, both unchanged-generation runs reported 109 passes, 5 client errors, and 0 skips. All five failures were direct nil Timer access in Client/Tests/BufferTests.lua. After fixture ownership changes, the first implementation run reached 122 passes and exposed one stale StorageTests path expectation; that assertion was corrected. | [013-baseline-a.log](../evidence/plans/013-baseline-a.log), [013-baseline-a-report.json](../evidence/plans/013-baseline-a-report.json), [013-baseline-b.log](../evidence/plans/013-baseline-b.log), [013-baseline-b-report.json](../evidence/plans/013-baseline-b-report.json), [013-implementation-a.log](../evidence/plans/013-implementation-a.log), [013-implementation-a-report.json](../evidence/plans/013-implementation-a-report.json) | None remaining for the task acceptance criteria. |
| Light runtime and source refresh | retained session 84889: package reload all; signals wait --client-ready --count 1 | Nanos World 1.160.0 / Unreal 5.7.4, run 0f3dd8438d65b51c5fe2865a. Full graphics client OOM was replaced by a ready light client. Fresh readiness followed package reloads; clogs-bridge forwarded client-originated package-load entries to the server. Scoped middleware client eval could not target the package because no environment export is defined; Collider exercised its loaded code. | [013-runtime-recovery.log](../evidence/plans/013-runtime-recovery.log), [013-runtime-status.json](../evidence/plans/013-runtime-status.json), [013-live-cross-side.log](../evidence/plans/013-live-cross-side.log) | None for the task criteria. |
| Repeated ordinary package suite | collider ptest clogs-bridge --session-id clogs-bridge-013-implementation-b; immediately repeat as implementation-c without reload | Both ordinary runs completed consecutively in runtime 0f3dd8438d65b51c5fe2865a: each 123 passes, 0 errors, 0 skips; server 79/0/0 and one light client 44/0/0. Reports confirm outcome=complete and connected_clients=1. | [013-implementation-b.log](../evidence/plans/013-implementation-b.log), [013-implementation-b-report.json](../evidence/plans/013-implementation-b-report.json), [013-implementation-c.log](../evidence/plans/013-implementation-c.log), [013-implementation-c-report.json](../evidence/plans/013-implementation-c-report.json) | None remaining for the task acceptance criteria. |
| Focused neighboring order regressions | collider testfile/clientfile focused pairs in 013-focused-orders.log | Storage/Config, Buffer/SettingsSync, RateLimit/RemoteHandler, and Capture/Reentrancy pairs passed in both neighboring orders on the same loaded generation; every focused run reported 0 errors and 0 skips. | [013-focused-orders.log](../evidence/plans/013-focused-orders.log) | None remaining for the task acceptance criteria. |
| Input provenance, lint and teardown | nat-test-inputs.py for all 12 declared suites; npx nanos-lint check .; stop owned light client and server through session 84889 | All 12 suite input preflights exited 0. nanos-lint reported no problems across 28 files. Retained session shutdown verified both server and clients STOPPED; no stale or inaccessible process was killed and no stale state was deleted. | [013-inputs-ptest.json](../evidence/plans/013-inputs-ptest.json), [013-inputs-client-reentrancy.json](../evidence/plans/013-inputs-client-reentrancy.json), [013-lint.log](../evidence/plans/013-lint.log), [013-runtime-status.json](../evidence/plans/013-runtime-status.json) | None remaining for the task acceptance criteria. |

## Next Steps

- [x] Implement owned fixtures and production runtime factories; add persistent assertion/skip/cancellation and repeat regressions.
- [x] Record the live light-client runtime, focused order runs, two consecutive full suite passes, lint, input closures, and graceful teardown.
- [ ] Request an independent `/review-task` pass; the author verification is complete.
