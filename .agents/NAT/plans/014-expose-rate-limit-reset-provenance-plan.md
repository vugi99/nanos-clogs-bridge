# Implementation Plan: Expose Rate Limit Reset Provenance

- **Task**: [014](../tasks/014-expose-rate-limit-reset-provenance.md)

- **Created At**: 2026-10-17T08:30:53+00:00

- **Status**: Implemented

## Task Reference

- **Task File**: [Task 014](../tasks/014-expose-rate-limit-reset-provenance.md)
- **Task Number**: 014
- **Priority**: Medium
- **Planning Date**: 2026-10-17
- **Source Baseline**: `b4370f8504fd284c7d478d7f914c278d29a7efff`
- **Objective**: Make temporary rate-limit controls and their reload reset visible in diagnostic captures.

## Questions and Recommendations

None. Requirements are recorded in the linked ticket; routine implementation choices below are recommendations, not claims of user decisions.

## Prerequisites

- [ ] [from task 007 Step 2] Rate-limit windows; current Done.
- [ ] [from task 009 Step 2] Settings synchronization; current Done.
- [ ] [from task 011 Step 2] Dev-mode drop summary; current Done.
- [ ] Recheck authoritative dependency indexes before implementation. The default minimum is **Implemented**; honor any stricter gate named below. Planning does not satisfy implementation or independent-review gates.
- [ ] Use an owned isolated worktree with canonical package name `clogs-bridge`. Read its package rules, Passage project rules and applicable NAT rules. Freeze real dependency revisions, including test-only fixtures, before live verification.

## Code Context and Decisions

Server/RateLimit.lua already has NewRateLimitRuntime with injected timer/settings/console providers and a ReportWindow summary; inspect current config/status exact path before editing.

Keep the change within the owning public boundary and retain existing error, lifecycle and authority contracts. Add named directly callable handlers and accurate LuaLS/realm annotations wherever behavior changes.

## Engine Assumptions

No new native behavior is required for the pure Lua portion. Native integration remains subject to the following probe gate.

- **UNVERIFIED on the execution build**: Observe real package reload/reset followed by a bounded client burst; verify status/drop-summary provenance and default restoration in the owned session, preserving feedback-loop controls.
- Before behavior that depends on this assumption, run the Step 1 probe through `python3 nanos-middleware/scripts/runner.py exec` against the **owned** managed session. Use the installed runner/manager session options; retain server/client replies and the exact command. Never use the shared standalone runtime for this plan.

## Implementation Steps

### Step 1: Capture focused behavior before implementation

**Goal**: Capture focused behavior before implementation.

**Files**: `Server/Tests/RateLimitTests.lua`.

**Actions**: First run the native probe: Observe real package reload/reset followed by a bounded client burst; verify status/drop-summary provenance and default restoration in the owned session, preserving feedback-loop controls. Then Set an override, create a bounded over-limit burst with deterministic clock, inspect status/summary, native reload, inspect reset, reapply override and reset defaults; assert bounded logs and unchanged server-derived identity.

**Verification**: Retain the observed assertion failure before changing behavior. If the baseline already passes, record that fact and investigate the remaining criterion; do not manufacture RED.

### Step 2: Expose settings/reset provenance

**Goal**: Expose settings/reset provenance.

**Files**: `Shared/Config.lua`, `Server/Commands.lua`.

**Actions**: Audit current command/status and settings generation paths. Expose effective MaxLogsPerSecond, current window duration and a bounded config generation/reset reason. Keep console overrides generation-local and preserve configured settings/sync semantics; avoid introducing a second mutable generation counter when one already exists.

**Verification**: Status identifies effective values before override, after override/reload, after reapply and after explicit reset.

### Step 3: Annotate bounded drop summaries

**Goal**: Annotate bounded drop summaries.

**Files**: `Server/RateLimit.lua`, `README.md`.

**Actions**: Include effective window/limit/provenance in the existing once-per-window summary, capturing the window active settings if changes occur mid-window. Preserve server-derived identity, guard self-logging and avoid redundant package prefixes. Document generation-local console override reset/reapply recipe.

**Verification**: Summary labels the actual burst limit, not an unrelated later setting; one bounded burst cannot cause forwarding recursion or per-entry summaries.

### Step 4: Run regressions and retain acceptance evidence

**Goal**: Run regressions and retain acceptance evidence.

**Files**: `Server/RateLimit.lua`, `Shared/Config.lua`, `Server/Commands.lua`, `Server/Tests/RateLimitTests.lua`, `Server/Tests/CommandTests.lua`, `README.md`.

**Actions**: Run the focused case on each applicable realm, then the relevant ordinary package suite. Re-run lifecycle-sensitive cases in the same owned session. Copy the correlated raw reports before closing that session.

**Verification**: Compare against the pre-change baseline; all task criteria need their specified evidence. Record unavailable native/client coverage as incomplete, never PASS.

## Acceptance Coverage

- **AC01**: A bounded burst after setting a limit produces a drop summary with the active limit; reload exposes the effective reset value.
- **AC02**: Reapplying the override after reload reproduces the control; teardown restores defaults and status confirms them.
- **AC03**: Existing rate-limit, settings sync and feedback-loop tests remain green.
- **AC04**: For behavior changes, add meaningful Collider regression tests first and retain the observed baseline and passing results. If the current revision already passes, record that result rather than manufacturing RED.
- **AC05**: Store retained captures under `.agents/NAT/evidence/plans/` when cited by a plan Execution Report, otherwise `evidence/tasks/`; copy Collider reports there before citation, index every artifact, and cite exact filenames. Record actual engine/dependency revisions and unavailable native coverage explicitly.
- **AC06**: Run configured managed lint for changed Lua and the relevant focused/full suites; documentation-only changes verify examples and links. Preserve package rules and report pre-existing diagnostics separately.

Use Step 1 for the baseline, the implementation steps for the functional assertions, and the final step for regression/lint/evidence criteria. The Execution Report must record a separate outcome per criterion; no criterion is satisfied by this plan alone.

## File Changes Summary

- `Server/RateLimit.lua` — modify existing file.
- `Shared/Config.lua` — modify existing file.
- `Server/Commands.lua` — modify existing file.
- `Server/Tests/RateLimitTests.lua` — modify existing file.
- `Server/Tests/CommandTests.lua` — modify existing file.
- `README.md` — modify existing file.
- `Collider.lua` / `nat-tests.json` — update only if adding/selecting test files or fixture closure; keep test tools out of production manifest requirements.

## Testing Strategy

- **Focused coverage**: Set an override, create a bounded over-limit burst with deterministic clock, inspect status/summary, native reload, inspect reset, reapply override and reset defaults; assert bounded logs and unchanged server-derived identity.
- Declare `testfile:Server/Tests/RateLimitTests.lua` and, when applicable, `clientfile:Server/Tests/RateLimitTests.lua` in `nat-tests.json`, even for empty fixture lists. Create the selected source file before preflight.
- From the server workspace: `python3 nanos-agent-tools/scripts/nat-test-inputs.py --package <owned-source> --name clogs-bridge --suite testfile --file Server/Tests/RateLimitTests.lua`; preflight `--suite ptest` separately with explicit pinned dependency/fixture mappings.
- Dispatch `collider testfile Packages/clogs-bridge/Server/Tests/RateLimitTests.lua` and applicable `collider clientfile Packages/clogs-bridge/Server/Tests/RateLimitTests.lua` through the owned runner. Then run `collider ptest clogs-bridge --session-id <fresh-id>` and require the matching complete terminal result and correlated JSON report. These are console commands, not host shell executables.
- Before live checks: declare/preflight inputs, inspect frozen manager provenance, then synchronize → reload → correlated run → copy reports → index evidence → teardown. Replace only the owned session if its frozen dependency closure changes.
- For changed Lua use authenticated managed lint: `python3 nanos-agent-tools/scripts/nat-lint.py --package <owned-source> --name clogs-bridge --session-id <owned-handle> --token-env NANOS_MANAGER_TOKEN --evidence <absolute-owned-NAT>/evidence/plans/014-lint-baseline.json` before changes; repeat with `--baseline <baseline.json>` and evidence `014-lint.json`. Report pre-existing diagnostics separately; do not silently relax a strict task criterion.
- Retain exact engine build, source/dependency revisions, realms, skips and controls. Native presentation needs actual client captures; unit mocks establish Lua logic only.

## Evidence Deliverables

All filenames below are **future deliverables**, not existing captures. Save plan-owned evidence under `evidence/plans/`, copy runtime JSON before session closure, and register exact filenames and owner IDs.

- `014-baseline.log` and, for changed behavior, `014-red.log`, `014-green.log`: observed focused outputs.
- `014-focused-report.json`, `014-suite-report.json`: correlated raw Collider reports; use realm-qualified suffixes when separate reports are emitted.
- `014-native-server.log`, `014-native-client.log`: required native probes where applicable; explicitly mark unexecuted cases.
- `014-verification.md`: per-criterion outcome, exact commands, revisions, limits and cleanup result; reference actual visual filenames when the scenario has presentation.
- `014-lint-baseline.json`, `014-lint.json`: managed lint where Lua changes.

Run `python3 nanos-agent-tools/scripts/nat-evidence-index.py <owned-source>/.agents/NAT --kind package --rebuild`, then `--check`. Link only real artifacts from Execution Report rows after execution.

## Risk Assessment

- Shared state or lifecycle residue can invalidate a passing isolated case: restore every owned seam/resource and repeat the relevant scenario.
- Native coverage can be unavailable: retain the partial result and its exact blocker without asserting completion.

## Estimated Time

- **Estimated Time**: 2–3 hours, excluding runtime/client availability and independent review.

## References

- [Task index](../tasks/INDEX.md); [plan index](INDEX.md).
- Package rules at `.agents/NAT/rules.md` when present; project rules at `passage-project/.agents/NAT/rules.md`; central NAT rules/settings in `nanos-agent-tools/` (workspace-relative locations).
- Current native signatures: nanos-docs-ai/official/api/; empirical lifecycle facts: nanos-docs-ai/verified_engine_behaviors.md.
- Linked task functional specifications and package rules remain authoritative; source inspection is planning evidence, not runtime acceptance.

## Implementation Notes

Implemented 2026-10-17 on Nanos World 1.160.1 / Unreal 5.7.4. Settings provenance lives in the
shared settings runtime (`Generation` plus `Reason`, forwarded by `GetSettingsProvenance`), the
limiter snapshots the cap and provenance when each window opens, and `clogs status` prints
`RateLimitWindowMs`, `SettingsGeneration` and `SettingsReason`. Reason tokens are
`package-defaults`, `console-override`, `custom-settings`, `reset` and the generic
`settings-change`.

The engine assumption in this plan is now verified on the execution build: a real
`reload_packages` reset the overridden limit and provenance to package defaults, reapplying the
override reproduced the throttling control, and teardown restored defaults. One caveat was
measured: scoped `lua_run <package>` is unavailable for clogs-bridge because the package exposes
no actor environment export, so the explicit `ResetSettings()` reason was verified by Collider
tests instead of a native console call. See the Execution Report rows and
`evidence/plans/014-verification.md`.

## Execution Report

No implementation, live probe or runtime test has been executed by this plan. Populate observed results and exact evidence links during `code-task`.

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Step 1 / AC04 — baseline and RED | collider testfile Server/Tests/RateLimitTests.lua, CommandTests.lua, ConfigTests.lua; collider ptest clogs-bridge --session-id clogs-bridge-014-baseline; then new assertions before implementation | Baseline on unchanged source: 12/0/0, 21/0/0, 11/0/0 focused and 129/0/0 ordinary suite. New assertions then failed before implementation: RateLimitTests 10 passes/5 errors, CommandTests 21 passes/3 errors (missing GetProvenance and missing summary provenance fields); no RED was manufactured. | [014-baseline.log](../evidence/plans/014-baseline.log), [014-baseline-suite-report.json](../evidence/plans/014-baseline-suite-report.json), [014-red.log](../evidence/plans/014-red.log) | Native probe executed after the baseline; baseline was unit/focused only. |
| Step 2 / AC01–AC02 — status provenance across reload | Offline managed session 34c75828e58446bfb73949fec42a64f1: clogs status; clogs set MaxLogsPerSecond 5; clogs set RateLimitReport true; clogs status; reload_packages; clogs status; reapply overrides; clogs status; teardown reload_packages; clogs status | Override status: MaxLogsPerSecond=5 RateLimitReport=true RateLimitWindowMs=1000 SettingsGeneration=3 SettingsReason=console-override. Reload status: MaxLogsPerSecond=200 RateLimitReport=false SettingsGeneration=1 SettingsReason=package-defaults. Reapply reproduced generation 3; teardown reload restored package defaults. | [014-native-server.log](../evidence/plans/014-native-server.log), [014-native-reload.json](../evidence/plans/014-native-reload.json), [014-native-teardown-reload.json](../evidence/plans/014-native-teardown-reload.json) | Scoped lua_run cannot target clogs-bridge (no environment export), so explicit ResetSettings generation=reset was verified by Collider tests instead of a native console call. |
| Step 3 / AC01–AC02 — annotated bounded drop summaries | Bounded client_lua_run floods of 40 and 12 unique Console.Log entries with MaxLogsPerSecond=5 and RateLimitReport=true; captured server console summaries | One bounded summary per window: 'Rate limit window: alex (76561197972837186, ID: 1) processed=5 dropped=35 limit=5 window=1000ms generation=3 reason=console-override.'; reapplied control: 'processed=5 dropped=7 limit=5 window=1000ms generation=3 reason=console-override.'. Server-derived identity, one warning and no recursion. Collider case pins the window-active limit/provenance snapshot against mid-window changes. | [014-native-burst.json](../evidence/plans/014-native-burst.json), [014-native-burst-reapplied.json](../evidence/plans/014-native-burst-reapplied.json), [014-native-server.log](../evidence/plans/014-native-server.log) | Client captures are console logs; native client presentation is not a task criterion. |
| Step 4 / AC03–AC06 — regressions, lint, evidence | collider testfile RateLimitTests.lua, CommandTests.lua, ConfigTests.lua; collider ptest clogs-bridge --session-id clogs-bridge-014-green; managed nat-lint.py --baseline; nat-evidence-index.py --rebuild/--check | Final revision: focused 15/0/0, 24/0/0, 11/0/0; ordinary suite 135 passes, 0 errors, 0 skips (server 89/0/0, light client 46/0/0), PTEST_SESSION_FINISH outcome=complete. Managed lint: no problems across 28 files, baseline comparison 0 added/0 existing/0 moved/0 resolved. Evidence audit: 0 unindexed, 0 rows without a file, 0 unresolved owners. | [014-green.log](../evidence/plans/014-green.log), [014-suite-report.json](../evidence/plans/014-suite-report.json), [014-focused-ratelimit-report.json](../evidence/plans/014-focused-ratelimit-report.json), [014-focused-commands-report.json](../evidence/plans/014-focused-commands-report.json), [014-focused-config-report.json](../evidence/plans/014-focused-config-report.json), [014-lint-baseline.json](../evidence/plans/014-lint-baseline.json), [014-lint.json](../evidence/plans/014-lint.json) | Engine 1.160.1 / Unreal 5.7.4 offline; collider 31c30063, middleware 9949939f pinned by nat-test-inputs. |
| AC05 — retained evidence record | Copied correlated Collider reports into evidence/plans; wrote the per-criterion verification record; rebuilt the evidence index | Every cited artifact exists under evidence/plans with exact filenames; revisions, engine build, limits and the unavailable native ResetSettings path are recorded explicitly. | [014-verification.md](../evidence/plans/014-verification.md), [014-inputs-ptest.json](../evidence/plans/014-inputs-ptest.json), [014-inputs-server-rate-limit.json](../evidence/plans/014-inputs-server-rate-limit.json) | Native package-scoped lua_run unavailable; recorded explicitly rather than claimed as pass. |

## Next Steps

- [x] Resolve any blocking question and recheck prerequisites.
- [x] Execute through `code-task` in an owned isolated source.
- [ ] Submit for independent review; do not mark upstream reviews complete from this plan.
