# Task: Expose Rate Limit Reset Provenance

- **Created At**: 2026-10-16T19:25:14+00:00

- **Status**: Implemented

## Title

Expose Rate Limit Reset Provenance

- **Priority**: Medium
- **Dependencies**: Tasks 007/009/011 existing rate-limit and settings contracts
- **Source**: [Fourth parallel run: collider seat A F-2](https://github.com/vugi99/nanos-agents-output/blob/master/collider-2026-10-16-tooling-friction.md)

## Objective

Make temporary rate-limit controls and their reload reset visible in diagnostic captures.

## Functional Specifications

1. Document that console overrides are generation-local and must be reapplied after reload; preserve existing configuration semantics.
2. Include the effective MaxLogsPerSecond/window and configuration generation or reset reason in status and drop summaries.
3. Keep drop summaries bounded and outside forwarding recursion; derive all client identity server-side.

## Acceptance Criteria

- [x] A bounded burst after setting a limit produces a drop summary with the active limit; reload exposes the effective reset value.
- [x] Reapplying the override after reload reproduces the control; teardown restores defaults and status confirms them.
- [x] Existing rate-limit, settings sync and feedback-loop tests remain green.
- [x] For behavior changes, add meaningful Collider regression tests first and retain the observed baseline and passing results. If the current revision already passes, record that result rather than manufacturing RED.
- [x] Store retained captures under `.agents/NAT/evidence/plans/` when cited by a plan Execution Report, otherwise `evidence/tasks/`; copy Collider reports there before citation, index every artifact, and cite exact filenames. Record actual engine/dependency revisions and unavailable native coverage explicitly.
- [x] Run configured managed lint for changed Lua and the relevant focused/full suites; documentation-only changes verify examples and links. Preserve package rules and report pre-existing diagnostics separately.

## Implementation Summary

Settings now expose a generation counter plus a change origin (`GetSettingsProvenance`),
`clogs status` prints `RateLimitWindowMs`, `SettingsGeneration` and `SettingsReason`, and
rate-limit drop summaries label the limit, window and provenance that were active when the
window opened. Console overrides are tagged `console-override`, persisted `Config.toml`
settings `custom-settings`, explicit resets `reset`, and a freshly loaded package
`package-defaults`, so a reload visibly resets temporary controls. README documents that
console overrides are generation-local and must be reapplied after reload.

Verification: focused Collider suites 15/0/0 (rate limit), 24/0/0 (commands), 11/0/0
(config); ordinary suite 135/0/0 in Nanos World 1.160.1 / Unreal 5.7.4; managed lint clean
across 28 files; native offline reload/override/burst/teardown probe with a bounded
40-entry flood producing one summary at `limit=5 window=1000ms generation=3
reason=console-override` and post-reload defaults. Full per-criterion record and evidence:
[014-verification.md](../evidence/plans/014-verification.md).

### Evidence Registration

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| AC01–AC02 native provenance | Offline session; `clogs set`, bounded `client_lua_run` floods, `reload_packages`, `clogs status` | Burst 40 → one summary `processed=5 dropped=35 limit=5 window=1000ms generation=3 reason=console-override`; reload → `MaxLogsPerSecond=200 SettingsGeneration=1 SettingsReason=package-defaults`; reapply → same control reproduced; teardown reload → defaults restored | [014-native-server.log](../evidence/plans/014-native-server.log), [014-native-burst.json](../evidence/plans/014-native-burst.json), [014-native-burst-reapplied.json](../evidence/plans/014-native-burst-reapplied.json) | Native explicit `ResetSettings()` console call unavailable (no package environment export); covered by Collider tests |
| AC03–AC04, AC06 suites and lint | `collider testfile ...`, `collider ptest clogs-bridge --session-id clogs-bridge-014-green`, managed `nat-lint.py` | Baseline 129/0/0; RED 10/5 and 21/3; GREEN focused 15/0/0, 24/0/0, 11/0/0; full 135/0/0; lint 0 problems and 0 baseline delta | [014-baseline.log](../evidence/plans/014-baseline.log), [014-red.log](../evidence/plans/014-red.log), [014-green.log](../evidence/plans/014-green.log), [014-suite-report.json](../evidence/plans/014-suite-report.json), [014-lint.json](../evidence/plans/014-lint.json) | None for the task criteria |
| AC05 evidence | Copied correlated Collider reports; indexed every cited artifact | All cited artifacts exist under `evidence/plans/` with exact filenames | [014-verification.md](../evidence/plans/014-verification.md) | Unavailable native coverage recorded explicitly |

## Guidance

### File Locations

- `Server/`
- `Shared/`
- `README.md`
- `Server/Tests/`

Confirm exact file locations against the current tree before implementation. Use the owning package's isolated source and pinned runtime closure. Keep unrelated consumers and world resources intact. This ticket records follow-up work; it does not certify acceptance or change earlier task/review statuses.

## Questions for the Implementer

None.

### Evidence Registration 2026-10-17T11:47:38+00:00

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Failure capture | collider testfile Server/Tests/RateLimitTests.lua; collider testfile Server/Tests/CommandTests.lua; collider ptest clogs-bridge --session-id clogs-bridge-014-green; managed nat-lint.py --baseline | Focused 15/0/0 and 24/0/0; ordinary suite 135 passes, 0 errors, 0 skips (server 89/0/0, light client 46/0/0); managed lint 0 problems across 28 files; native offline reload/override/burst/teardown probe verified summary limit/window/generation/reason and default restoration. | [plans/014-red.log](../evidence/plans/014-red.log) | See artifact and owning execution report |
| Passing capture | collider testfile Server/Tests/RateLimitTests.lua; collider testfile Server/Tests/CommandTests.lua; collider ptest clogs-bridge --session-id clogs-bridge-014-green; managed nat-lint.py --baseline | Focused 15/0/0 and 24/0/0; ordinary suite 135 passes, 0 errors, 0 skips (server 89/0/0, light client 46/0/0); managed lint 0 problems across 28 files; native offline reload/override/burst/teardown probe verified summary limit/window/generation/reason and default restoration. | [plans/014-green.log](../evidence/plans/014-green.log) | See artifact and owning execution report |
