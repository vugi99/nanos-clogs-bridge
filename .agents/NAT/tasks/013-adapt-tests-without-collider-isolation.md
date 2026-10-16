# Task: Adapt Logging Fixtures to Shared State

- **Priority**: High

- **Created At**: 2026-10-14T20:30:39+00:00

- **Status**: Done

## Title

Adapt Logging Fixtures to Shared State

## Objective

Make ClogsBridge tests restore the live logging configuration, capture state and storage ownership after every exit.

## Findings and Scope

This ticket follows the removal of Collider isolation. The earlier [Collider consumer audit](../../../../collider/.agents/NAT/evidence/plans/067-consumer-disposition.md) found no direct external calls to retired APIs and did not execute this package's complete suite. The unchanged package baseline was run twice on Nanos World 1.160.0 / Unreal 5.7.4: each ordinary run produced 109 passes, 5 client errors, and 0 skips. All five errors were direct nil Timer access in Client/Tests/BufferTests.lua. See the plan execution report and paired baseline captures. Existing completed reviews and historical evidence retain their original status.

- [Server/Tests/StorageTests.lua](../../../Server/Tests/StorageTests.lua) — Changes the live BaseDirectory/session to clogs-temp; inline cleanup restores a hardcoded clogs directory and starts a replacement session.
- [Server/Tests/ConfigTests.lua](../../../Server/Tests/ConfigTests.lua) — Assumes default settings at entry and resets defaults afterward, which can overwrite previously configured live settings.
- [Client/Tests/SettingsSyncTests.lua](../../../Client/Tests/SettingsSyncTests.lua) — Restores defaults rather than the actual pre-test configuration.
- [Client/Tests/BufferTests.lua](../../../Client/Tests/BufferTests.lua) — Changes live buffer/timer configuration; inspect capture and pending entry lifetime across files.

## Functional Specifications

1. Use ordinary `collider ptest clogs-bridge --session-id <unique-id>`; `--isolate`/`-i` and per-file module rollback are retired. `Collider.Isolate()` only changes the test environment fallback. Package tables, caches, closures and native registrations remain shared.
2. Reproduce the specific shared-state or cleanup issue before implementing fixture changes. Add meaningful persistent cleanup/repeat regressions first where a code change is required; record a passing baseline honestly when no failure reproduces.
3. Preserve coverage and production lifecycle/authority contracts. Use public factories/disposal/reset APIs or fixture-owned helpers; any necessary production seam must be narrow and separately justified.
4. Capture the actual pre-test settings/capture/timer state and restore it after assertions, skips, errors and async timeout. Initialize deterministic test defaults explicitly inside each fixture.
5. Use a run-owned temporary storage subtree and fixture-owned session/handles. Close before deleting only owned files; avoid rewriting production BaseDirectory or discarding a live session to simulate component storage.
6. Use protected cleanup helpers or supported after hooks instead of relying on successful inline cleanup. Preserve the existing protected warning/remote capture helpers.
7. Drain/dispose only owned buffer entries, timers, limiter records and subscriptions; suppress bridge-generated warnings/forwarding feedback during fixture transitions.
8. Coordinate with task 012 Improve Test Maintainability and retain its implemented cleanup work. This task adds exact pre-state preservation and shared-session repeat/failure coverage.

## Acceptance Criteria

- [x] Each listed state mutation/registration has an explicit fixture owner and a documented disposal/restoration boundary; unrelated package state survives.
- [x] Focused regressions demonstrate cleanup on assertion failure and skip; async cases additionally demonstrate cancellation/timeout cleanup where applicable.
- [x] The complete ordinary package suite passes twice consecutively in the same loaded generation, without reload between ordinary runs. Use distinct session IDs, inspect terminal report outcome/errors and record actual server/client coverage and skips. Irreversible lifecycle cases use a separately documented disposable boundary.
- [x] Immediate repeat of affected registration/name fixtures cannot collide even within the same second. Run focused tests before and after relevant neighboring files to detect order dependence.
- [x] Required native, database and cross-side behavior remains covered; the package uses native File storage and no database layer. A real light client completed client tests, and clogs-bridge forwarded client-originated package-load log entries to the server.
- [x] Meaningful fixture code changes retain an actual pre-fix failure and post-fix passing result; documentation-only or already-passing checks record their actual baseline without fabricated red output.
- [x] Changed Lua follows package/project rules and passes configured nanos-lint from the package root. Documentation links and active verification commands are consistent with current Collider.
- [x] Retained captures and copied Collider JSON reports are stored under `evidence/plans/` when cited by a plan Execution Report, otherwise `evidence/tasks/`; maintain its INDEX.md and cite exact filenames, commands, revisions, engine build, realms and limitations.

## Guidance

### File Locations

Use the linked files above as the initial scope, then audit every test selected by [Shared/Collider.lua](../../../Shared/Collider.lua). Place shared fixture helpers outside manifest discovery patterns. Consult [Collider shared-state cleanup guidance](../../../../collider/README.md) and preserve existing public factories and protected cleanup helpers.

### Verification Sequence

During implementation, establish the baseline, add the focused cleanup/repeat regression, adapt ownership, then run focused and repeated ordinary suites. A terminal finish marker alone is insufficient: inspect the copied report for errors, skips, expected client roster and outcomes. Provider-wide teardown belongs in an explicit disposable phase; ordinary suite success must not depend on silently reloading between files.

## Questions for the Implementer

None.

## Implementation Summary

Owned runtime factories and fixture helpers now isolate settings, capture, buffer timers, storage, rate-limit state, command outputs, and settings synchronization. Cleanup covers normal completion, failed assertions, skips, and capture timeout/cancellation behavior. See the linked plan execution report for live server/client verification on Nanos World 1.160.0 / Unreal 5.7.4.

### Evidence Registration 2026-10-15T00:04:22+00:00

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Failure capture | collider ptest clogs-bridge --session-id clogs-bridge-013-implementation-b; repeat implementation-c without reload | Both consecutive ordinary suites completed with 123 passes, 0 errors and 0 skips (server 79/0/0, light client 44/0/0); focused orders and lint also passed. | [013-red-baseline.log](../evidence/tasks/013-red-baseline.log) | See artifact and owning execution report |
| Passing capture | collider ptest clogs-bridge --session-id clogs-bridge-013-implementation-b; repeat implementation-c without reload | Both consecutive ordinary suites completed with 123 passes, 0 errors and 0 skips (server 79/0/0, light client 44/0/0); focused orders and lint also passed. | [013-green-suite.log](../evidence/tasks/013-green-suite.log) | See artifact and owning execution report |
