# Task Review 004: Adapt Logging Fixtures to Shared State

- **Issues Left**: 2

- **Issues Found**: 2

- **Task**: [013](../../tasks/013-adapt-tests-without-collider-isolation.md)

- **Status**: Pending

## Task Reference

- **Task File**: [013-adapt-tests-without-collider-isolation.md](../../tasks/013-adapt-tests-without-collider-isolation.md)
- **Task Number**: 013
- **Created At**: 2026-10-15T18:42:29+00:00
- **Review Date**: 2026-10-15
- **Revision**: `bc0482f` (clean implementation at review entry)

## Summary

**Overall Status**: PARTIAL
**Acceptance Criteria**: 6/8 passed; 2 partial
**Findings Breakdown**: Critical: 0, Major: 1, Minor: 1, NITs: 0

Two independent ordinary suites pass at default live settings, but the new dependency seam is remotely reachable, and several fixtures still assume the live bridge is enabled. No implementation fixes were made by this review.

## Verification Context

Nanos World 1.160.0 / Unreal 5.7.4, Linux server and one real Windows light client; owned standalone run `a9b8f9811d72604788b4ee9f`, retained middleware session. Input preflight ran before launch: [004-inputs.json](../../evidence/reviews/tasks/004-inputs.json). Existing workspace Config.toml was used without modification; additional loaded packages were present, so this is standalone shared-runtime verification rather than a frozen manager closure. No reload occurred between review runs. Client readiness was confirmed before execution. JSON report copies redact the player's name/Steam ID; logs retain the selected command-era output.

Commands: `collider ptest clogs-bridge --session-id clogs-review-013-a`, then `clogs-review-013-b`; each waited for its exact PTEST_SESSION_FINISH marker with required outcome=complete and inspected the terminal JSON. Both reported server 79/0/0, client 44/0/0, one expected client with status=reported and no skips. Native File sync/async/cleanup cases executed. Next, a single malicious-extra-argument remote was sent through middleware client eval. Finally, `clogs stop` seeded nondefault settings before `clogs-review-013-disabled`; it reported server 73/6/0 and client 38/6/0, outcome=failed. `clogs start` restored the seeded setting before owned runtime teardown.

## Acceptance Criteria Results

| Criterion | Status | Evidence | Notes |
| --- | --- | --- | --- |
| 1. Explicit ownership/restoration; unrelated state survives | PARTIAL | [004-R002-disabled.json](../../evidence/reviews/tasks/004-R002-disabled.json); Server/Tests/CommandTests.lua:123,281; Client/Tests/CaptureTests.lua:53 | Runtime factories separate mutable state and helpers protect cleanup. R002 shows remaining dependence on unrelated live settings. |
| 2. Assertion/skip and applicable timeout/cancellation regressions | PASS | [004-suite-a.json](../../evidence/reviews/tasks/004-suite-a.json), [004-suite-b.json](../../evidence/reviews/tasks/004-suite-b.json); Shared/Tests/FixtureTests.lua:9; Server/Tests/StorageTests.lua:251; Client/Tests/ReentrancyTests.lua:89 | Settings and storage assertion/skip regressions execute; capture backstop and cancelled late callback cases execute synchronously with synthetic timers. These are component tests, not native timer scheduling proof. |
| 3. Two complete ordinary runs without reload | PASS | [004-suite-a.log](../../evidence/reviews/tasks/004-suite-a.log), [004-suite-a.json](../../evidence/reviews/tasks/004-suite-a.json), [004-suite-b.log](../../evidence/reviews/tasks/004-suite-b.log), [004-suite-b.json](../../evidence/reviews/tasks/004-suite-b.json) | Both default-state runs: 123 total passes, 0 errors/skips, 79 server and 44 client tests, same owned run/generation. |
| 4. Immediate repeats and neighboring file orders | PASS | [004-suite-a.json](../../evidence/reviews/tasks/004-suite-a.json), [004-suite-b.json](../../evidence/reviews/tasks/004-suite-b.json); [013-focused-orders.log](../../evidence/plans/013-focused-orders.log) | Review repeats full manifests without reload; same-second storage reinitialization test passes. Inspected author's explicit neighboring-order capture; did not independently rerun every focused permutation. |
| 5. Native and cross-side behavior; preserve authority contracts | PARTIAL | [004-suite-a.json](../../evidence/reviews/tasks/004-suite-a.json), [004-R001-remote.log](../../evidence/reviews/tasks/004-R001-remote.log); [013-live-cross-side.log](../../evidence/plans/013-live-cross-side.log) | Native File and real client suite coverage retained; no database layer. Real client request reaches new test-only dependencies at the server boundary (R001). |
| 6. Actual pre-fix and post-fix evidence | PASS | [013-baseline-a-report.json](../../evidence/plans/013-baseline-a-report.json), [013-baseline-b-report.json](../../evidence/plans/013-baseline-b-report.json), [004-suite-a.json](../../evidence/reviews/tasks/004-suite-a.json) | Inspected retained baseline: five Timer nil client failures; corrected source independently passes. Historical red was not recreated or relabeled as a new review observation. |
| 7. Rules, lint, links and current commands | PASS | [004-lint.json](../../evidence/reviews/tasks/004-lint.json) | Independent nat-lint.py: no problems across 28 files. Active ptest and clientfile commands follow current Collider. Security defect is separately assessed in criterion 5/R001. |
| 8. Retained provenance and indexed captures | PASS | [004-inputs.json](../../evidence/reviews/tasks/004-inputs.json), [013-inputs-ptest.json](../../evidence/plans/013-inputs-ptest.json) | Implementation evidence remains with its original task/plan owners; review captures live under evidence/reviews/tasks and are indexed. |

## Findings

### R001 [MAJOR] Keep fixture dependencies outside the remote callback's arguments

- **Location**: `Server/Index.lua:153-156,175,201`.
- **Category**: Unvalidated Remote Inputs / Rate Limiting.
- **Description**: `HandleRemoteLog(player, entry, dependencies)` is registered directly with SubscribeRemote. The engine supplies the Player and forwards all remaining client arguments. A client can append `{rate_limit_allow=true}` after an otherwise valid entry; the server calls this boolean at line 175 before its limiter executes. Passing another truthy scalar can also fail while indexing dependencies. Every request can therefore produce an unthrottled server Lua error instead of following the existing validation/limiting contract. This is introduced by the task's new production seam. The observed effect is a callback exception; server process termination or arbitrary code execution was not observed or claimed.
- **Evidence Files**: [004-R001-reproduce.lua](../../evidence/reviews/tasks/004-R001-reproduce.lua), [004-R001-remote.log](../../evidence/reviews/tasks/004-R001-remote.log). Sent once from the connected light client through `runner.py eval --client`; actual engine response: `Lua Error on User Defined Event: 'ClogsBridge:SubmitLog'`, `Index.lua:175: attempt to call a boolean value (local 'rate_limit_allow')`.
- **Remediation**: Register a named two-argument network adapter which calls the internal handler with server-owned dependencies only. Keep dependency injection internal or expose an owned handler factory. Merely accepting any client table as the dependencies object is insufficient. Add a real boundary regression with extra scalar/table arguments and confirm the production limiter still runs.

### R002 [MINOR] Remove remaining assumptions that live logging is enabled

- **Location**: `Server/Tests/CommandTests.lua:123,281`; `Client/Tests/CaptureTests.lua:53`; `Shared/Tests/FilterTests.lua:23-46`; `Client/Tests/FilterTests.lua:17-25`.
- **Category**: Test Fixture State / Incomplete Scope Audit.
- **Description**: New owned command/capture tests assert that the separate live Enabled value equals true rather than comparing with its pre-test value. The manifest-selected filtering tests also derive inputs from live GetSettings, leaving Enabled and sometimes LogTypes dependent on operator configuration. Running the ordinary suite after the supported `clogs stop` command yields 12 errors despite healthy production behavior: six server and six client errors. Four shared filtering failures occur in each realm; the server adds two command failures, while the client adds capture/default-filter failures. This defeats deterministic fixtures under nondefault pre-state. The untouched filtering cases are an uncompleted part of the task's explicit audit of every manifest-selected test, rather than a newly introduced production regression.
- **Evidence Files**: [004-R002-disabled.log](../../evidence/reviews/tasks/004-R002-disabled.log), [004-R002-disabled.json](../../evidence/reviews/tasks/004-R002-disabled.json). Same source/generation/client as the two passing runs; only `clogs stop` seeds the differing configuration. Terminal outcome=failed, 111 passes, 12 errors, 0 skips.
- **Remediation**: Snapshot live values for preservation assertions. Build pure filtering inputs from BuildDefaultSettings or an owned settings model and initialize relevant keys explicitly. Add a persistent nondefault-prestate regression and verify both realms preserve the seeded disabled state after normal/failure/skip paths. Do not enable or reset the live bridge to make tests pass.

## Recommendations

1. Address R001 before accepting the production seam; retain an actual extra-argument network regression.
2. Address R002 and repeat the full suite twice with nondefault live configuration in both realms, then independently verify both findings with review-resolutions.
3. Keep task/plan Reviewed and this review Pending until both findings are resolved. Historical completed reviews remain unchanged.
