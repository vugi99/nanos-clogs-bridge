# Task Review 005: Expose Rate Limit Reset Provenance

- **Issues Left**: 0

- **Issues Found**: 0

- **Task**: [014](../../tasks/014-expose-rate-limit-reset-provenance.md)

- **Created At**: 2026-10-18T01:44:25+00:00

- **Status**: Done

## Task Reference

- **Task File**: [014-expose-rate-limit-reset-provenance.md](../../tasks/014-expose-rate-limit-reset-provenance.md)
- **Task Number**: 014
- **Review Date**: 2026-10-18
- **Revision**: `3c11b9e9a01e4500cd5607a0426e4adca057a808` (unchanged throughout the review)
- **Baseline for the review branch**: `3c11b9e` (the task implementation commit; no production or test file was edited by this review)

## Summary

**Overall Status**: PASS
**Acceptance Criteria**: 6/6 passed
**Findings Breakdown**: Critical: 0, Major: 0, Minor: 0, NITs: 0

The implementation was audited at source level and re-verified at runtime on the unchanged revision. Reviewed files: `Shared/Config.lua`, `Server/RateLimit.lua`, `Server/Commands.lua`, `Server/Index.lua`, `Server/Tests/RateLimitTests.lua`, `Server/Tests/CommandTests.lua` and `README.md`. The native replay independently reproduced both the override-era and package-default states, the bounded one-summary-per-window behavior and the reload reset. Focused server suites, focused client settings-sync and reentrancy suites, the ordinary package suite and managed lint are all green. No production code, test code or existing record was altered by this review.

## Verification Context

- **Engine**: Nanos World 1.160.1 / Unreal Engine 5.7.4, Linux offline server, one online light client (player 1). Steam was healthy; no `-offline` client argument was used.
- **Manager session**: `6542e8bdec41441083aac51a7a77cb91`, owner/workspace `w6-clogs-review`, `config_source=Config.w6-test.toml`; closed after the captures with `client_summary.used=0`.
- **Client readiness**: authenticated `client_lua_run all` round trip returned `W6_CLOGS_REV_319` from player 1 (`ok=true`) before any named test: [005-client-readiness.json](../../evidence/reviews/tasks/005-client-readiness.json).
- **Input preflights** (`nat-test-inputs.py`): [005-inputs-ptest.json](../../evidence/reviews/tasks/005-inputs-ptest.json), [005-inputs-ratelimit.json](../../evidence/reviews/tasks/005-inputs-ratelimit.json), [005-inputs-command.json](../../evidence/reviews/tasks/005-inputs-command.json), [005-inputs-config.json](../../evidence/reviews/tasks/005-inputs-config.json). Review dependency provenance is collider `a24b7e36832c270fc8cef81f623dfb483b43b129` and middleware `9949939f501b2342be31e87225e91e4d6fde3d5e`; the author's retained task evidence pinned collider `31c30063`. The review therefore also confirms the package against the newer workspace collider revision.
- **Sequence**: three focused server suites and the full package suite ran first at default live settings. The full suite left the live settings values restored but advanced the in-memory generation counter (measured caveat below). The native replay therefore began with `reload_packages`, then applied the overrides, produced the bounded bursts, reloaded, reapplied, produced the second burst and reloaded for teardown. Every status and summary line cited in the tables is from those captures.
- **Commands**:
  - `collider testfile Packages/clogs-bridge/Server/Tests/RateLimitTests.lua --session-id clogs-review-005-ratelimit` → 15 passes, 0 errors, 0 skips.
  - `collider testfile Packages/clogs-bridge/Server/Tests/CommandTests.lua --session-id clogs-review-005-command` → 24/0/0.
  - `collider testfile Packages/clogs-bridge/Server/Tests/ConfigTests.lua --session-id clogs-review-005-config` → 11/0/0.
  - `collider clientfile Packages/clogs-bridge/Client/Tests/SettingsSyncTests.lua --session-id clogs-review-005-settingssync` → Client 1: 5/0/0.
  - `collider clientfile Packages/clogs-bridge/Client/Tests/ReentrancyTests.lua --session-id clogs-review-005-reentrancy` → Client 1: 7/0/0.
  - `collider ptest clogs-bridge --session-id ptest-w6-clogs-review-005` → 135/0/0 (Server 89/0/0, Client 1 46/0/0), `outcome=complete`.
  - Managed `nat-lint.py` with the pre-change `014-lint-baseline.json` → `no problems found across 28 files`, comparison 0 added / 0 existing / 0 moved / 0 resolved.
  - Native `clogs status`, `clogs set MaxLogsPerSecond 5`, `clogs set RateLimitReport true`, bounded `client_lua_run` floods of 40 and 12 entries, `reload_packages` reset/reapply/teardown (exact lines in [005-native-server.log](../../evidence/reviews/tasks/005-native-server.log)).

## Acceptance Criteria Results

| Criterion | Status | Evidence | Notes |
| --- | --- | --- | --- |
| AC01 — a bounded burst after setting a limit produces a drop summary with the active limit; reload exposes the effective reset value | PASS | [005-native-server.log](../../evidence/reviews/tasks/005-native-server.log); [005-native-status-defaults.json](../../evidence/reviews/tasks/005-native-status-defaults.json); [005-native-status-override.json](../../evidence/reviews/tasks/005-native-status-override.json); [005-native-burst-40.json](../../evidence/reviews/tasks/005-native-burst-40.json); [005-native-burst-40-summary.json](../../evidence/reviews/tasks/005-native-burst-40-summary.json); [005-native-status-reset.json](../../evidence/reviews/tasks/005-native-status-reset.json) | After `reload_packages`, status reported `MaxLogsPerSecond=200`, `RateLimitReport=false`, `RateLimitWindowMs=1000`, `SettingsGeneration=1`, `SettingsReason=package-defaults`. Two console overrides produced `SettingsGeneration=3`, `SettingsReason=console-override`. A bounded 40-entry client flood produced exactly one `Rate limit window: … processed=5 dropped=35 limit=5 window=1000ms generation=3 reason=console-override.` summary plus one throttled warning. The next `reload_packages` restored `MaxLogsPerSecond=200`, `RateLimitReport=false`, generation 1 and `package-defaults`. Identity in the summary is the server-derived player name/SteamID/ID from the `Player` argument. |
| AC02 — reapplying the override after reload reproduces the control; teardown restores defaults and status confirms them | PASS | [005-native-server.log](../../evidence/reviews/tasks/005-native-server.log); [005-native-status-reapplied.json](../../evidence/reviews/tasks/005-native-status-reapplied.json); [005-native-burst-12.json](../../evidence/reviews/tasks/005-native-burst-12.json); [005-native-burst-12-summary.json](../../evidence/reviews/tasks/005-native-burst-12-summary.json); [005-native-status-teardown.json](../../evidence/reviews/tasks/005-native-status-teardown.json); [005-native-teardown-reload.json](../../evidence/reviews/tasks/005-native-teardown-reload.json) | Reapplying `MaxLogsPerSecond=5` and `RateLimitReport=true` after the reset reproduced `SettingsGeneration=3` / `console-override`; a bounded 12-entry flood produced one summary with `processed=5 dropped=7 limit=5 window=1000ms generation=3 reason=console-override`, so the console control is reproducible. The teardown `reload_packages` restored `MaxLogsPerSecond=200`, `RateLimitReport=false`, `SettingsGeneration=1`, `SettingsReason=package-defaults`. |
| AC03 — existing rate-limit, settings-sync and feedback-loop tests remain green | PASS | [005-focused-ratelimit.log](../../evidence/reviews/tasks/005-focused-ratelimit.log); [005-focused-ratelimit-report.json](../../evidence/reviews/tasks/005-focused-ratelimit-report.json); [005-focused-command.log](../../evidence/reviews/tasks/005-focused-command.log); [005-focused-command-report.json](../../evidence/reviews/tasks/005-focused-command-report.json); [005-focused-config.log](../../evidence/reviews/tasks/005-focused-config.log); [005-focused-config-report.json](../../evidence/reviews/tasks/005-focused-config-report.json); [005-focused-settingssync.log](../../evidence/reviews/tasks/005-focused-settingssync.log); [005-focused-settingssync-report.json](../../evidence/reviews/tasks/005-focused-settingssync-report.json); [005-focused-reentrancy.log](../../evidence/reviews/tasks/005-focused-reentrancy.log); [005-focused-reentrancy-report.json](../../evidence/reviews/tasks/005-focused-reentrancy-report.json); [005-suite.log](../../evidence/reviews/tasks/005-suite.log); [005-suite-report.json](../../evidence/reviews/tasks/005-suite-report.json) | Focused RateLimit 15/0/0, Command 24/0/0, Config 11/0/0; focused Client SettingsSync 5/0/0 and Reentrancy (feedback-loop guard) 7/0/0. The ordinary package suite reported `135 passes, 0 errors, 0 skips` with Server 89/0/0 and Client 1 46/0/0 and the exact terminal marker `PTEST_SESSION_FINISH id=ptest-w6-clogs-review-005 selector=clogs-bridge outcome=complete`. |
| AC04 — add meaningful Collider regression tests first and retain the observed baseline and passing results; no manufactured RED | PASS | [014-baseline.log](../../evidence/plans/014-baseline.log); [014-red.log](../../evidence/plans/014-red.log); [014-green.log](../../evidence/plans/014-green.log); review-current focused logs above | Inspected the retained pre-change baseline (129/0/0 ordinary, focused 12/0/0, 21/0/0, 11/0/0), the genuine pre-implementation failures (RateLimitTests 10 passes/5 errors; CommandTests 21 passes/3 errors, with assertion/missing-provenance diagnostics), and the final 15/0/0, 24/0/0, 11/0/0 and 135/0/0 results. The new cases cover the summary's window-active limit and provenance snapshot, status provenance, console-set generation, `ResetSettings` reason, and a reloaded generation/reapply/reset sequence; the review independently confirmed the assertions and the current passing result. RED was not recreated against the final revision and is not relabelled as a review observation; the historical capture was inspected, not regenerated. |
| AC05 — retained captures under `evidence/plans/` when cited by the plan, Collider reports copied before citation, every artifact indexed with exact filenames, engine/dependency revisions and unavailable native coverage recorded | PASS | [014-verification.md](../../evidence/plans/014-verification.md); [014-inputs-ptest.json](../../evidence/plans/014-inputs-ptest.json); [014-suite-report.json](../../evidence/plans/014-suite-report.json); [005-inputs-ptest.json](../../evidence/reviews/tasks/005-inputs-ptest.json); [005-evidence-index-check.log](../../evidence/reviews/tasks/005-evidence-index-check.log) | The plan's Execution Report cites `014-*` captures under `evidence/plans/`; all links in the task, plan and verification record resolve to existing artifacts. The retained verification record states Nanos World 1.160.1 / Unreal 5.7.4 and the pinned dependency revisions. The unavailable native coverage is explicit: package-scoped `lua_run` cannot target `clogs-bridge` (no environment export), so the explicit `ClogsBridge.ResetSettings()` `reset` reason is covered by the Collider CommandTests case instead of a native console call. Review captures are separately owned under `evidence/reviews/tasks/`; the index audit after registration reports `0 unindexed, 0 rows without a file, 0 unresolved owner(s)`. |
| AC06 — configured managed lint for changed Lua and relevant focused/full suites; documentation examples verified | PASS | [005-lint.json](../../evidence/reviews/tasks/005-lint.json); [014-lint-baseline.json](../../evidence/plans/014-lint-baseline.json); [005-suite.log](../../evidence/reviews/tasks/005-suite.log); `README.md:55-92` | Managed authenticated `nat-lint.py` on the unchanged revision completed with no problems across 28 files and `0 added, 0 existing, 0 moved, 0 resolved` against the pre-change baseline. Focused and full suites are listed under AC03/AC04. The README's generation-local override guidance, reapply recipe, status fields (`RateLimitWindowMs`, `SettingsGeneration`, `SettingsReason`) and the summary fields (`processed`, `dropped`, `limit`, `window`, `generation`, `reason`) match the actual runtime captures; the example limit/generation values are illustrative, while the field names and shape are exact. |

**Result**: 6 PASS, 0 FAIL, 0 PARTIAL.

## Findings

None.

## Observations, Limits and Caveats

These are recorded for transparency; none fails an acceptance criterion, so none is a review finding requiring remediation.

1. **Post-suite settings-generation residue.** Because the package suite ran before the native replay, `clogs status` immediately after the suite reported `SettingsGeneration=151 SettingsReason=settings-change` while the effective values were already restored to defaults (`MaxLogsPerSecond=200`, `RateLimitReport=false`): [005-post-suite-generation-residue.log](../../evidence/reviews/tasks/005-post-suite-generation-residue.log). Pre-existing fixtures seed and restore live settings through `Fixtures.ApplySettings(ClogsBridge, …)`, which advances the in-memory generation and does not pass a reason. A package reload reset it to `SettingsGeneration=1 SettingsReason=package-defaults` (captured above). The counter is therefore a truthful "changes since load" signal, but after a test run it is not a clean package-default state until a reload. Optional future test-isolation work could restore provenance in fixtures or tag fixture seeding with a distinct reason; it is outside task 014's acceptance criteria.
2. **Explicit `ResetSettings()` remains unit-covered only.** The `reset` reason path is exercised by `Server/Tests/CommandTests.lua` (11-status/console/ResetSettings cases). Package-scoped native `lua_run` is unavailable for this package, so the review did not claim a native reset-console capture; AC01/AC02's teardown requirement is met by the documented `reload_packages` default restoration.
3. **Client identity in captures.** Review captures retain the connected test client's player name and SteamID in the rate-limit summary, exactly as emitted by the server and as in the author's retained capture. The identity is server-derived from the `Player` argument; no client-supplied identity is used.
4. **Dependency revision difference.** The author's retained evidence pinned collider `31c30063`; this review's preflight and suite ran against collider `a24b7e36` and middleware `9949939f`. The unchanged package revision passes on both the retained author run and this newer collider snapshot.

## Recommendations

1. No remediation is required for task 014. Move task 014 and its linked plan to `Done`; keep this review `Done` with `Issues Found: 0` / `Issues Left: 0`.
2. Optional follow-up outside this task: make logging fixtures preserve or explicitly label settings provenance so a suite does not leave a large generic `settings-change` generation in an operator-facing status.
3. Keep the documented reapply-after-reload recipe; the native replay confirmed that console overrides are generation-local and that reapplication reproduces the control.
