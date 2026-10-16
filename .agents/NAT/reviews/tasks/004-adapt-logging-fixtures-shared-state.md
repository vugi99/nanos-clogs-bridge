# Task Review 004: Adapt Logging Fixtures to Shared State

- **Issues Left**: 0

- **Issues Found**: 2

- **Task**: [013](../../tasks/013-adapt-tests-without-collider-isolation.md)

- **Status**: Done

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

## Fixes Applied & Resolution

Both findings are **Fixed, verification pending** independent verification. Corrections were made on the pinned baseline `eac7359` and validated on Nanos World 1.160.0 / Unreal 5.7.4 with one real light client in the owned managed session `9324ce39e8184857bc564c76804378fd` (workspace `review-clogs-bridge-004`, inputs [004-address-inputs.json](../../evidence/reviews/tasks/004-address-inputs.json)). The original findings, acceptance results and evidence above are preserved unchanged.

### R001 [MAJOR] Keep fixture dependencies outside the remote callback's arguments — Fixed, verification pending

- `Server/Index.lua`: the registration `Events.SubscribeRemote("ClogsBridge:SubmitLog", ClogsBridge.HandleRemoteLog)` is replaced by the two-argument network entry point `ClogsBridge.NewRemoteLogHandler(dependencies)`. The registered adapter accepts exactly `(player, entry)` and binds server-owned dependencies, so client-supplied arguments can never replace them. `ClogsBridge.HandleRemoteLog(player, entry, dependencies)` remains the internal seam for fixtures.
- `Client/Index.lua`: the symmetric outbound registration now uses the named one-argument adapter `HandleSyncSettingRemote(payload)`; `ClogsBridge.HandleSyncSetting(payload, settings_runtime)` keeps its fixture-only second parameter. This applies the same rule to the package's other `SubscribeRemote` registration.
- `Server/Tests/RemoteHandlerTests.lua`: two persistent boundary regressions. "network entry point ignores extra client arguments" invokes the handler through an engine-shaped `InvokeRemote` helper with an extra table, an extra scalar, a mixed extra argument list and no extra argument, and asserts that the server-owned limiter and printer each ran four times. "network entry point validates before the limiter" sends malformed entries together with extra scalar/table arguments and asserts that the limiter is never reached.
- Author checks: the review repro and two stronger variants were sent from the connected light client. Pre-fix [004-R001-boundary-red.log](../../evidence/reviews/tasks/004-R001-boundary-red.log) reproduces two unthrottled errors (`Server/Index.lua:175` boolean call for the table argument, `Server/Index.lua:155` number index for the scalar argument). Post-fix [004-R001-boundary-fixed.log](../../evidence/reviews/tasks/004-R001-boundary-fixed.log) shows all three extra-argument requests printed through the production limiter/identity/print path with zero `Lua Error on User Defined Event` lines. Focused run `collider testfile Packages/clogs-bridge/Server/Tests/RemoteHandlerTests.lua`: 10 passes, 0 errors, 0 skips.

### R002 [MINOR] Remove remaining assumptions that live logging is enabled — Fixed, verification pending

- `Server/Tests/CommandTests.lua:123,281`: both assertions snapshot the live `Enabled` value before the fixture command and compare with that snapshot afterwards.
- `Client/Tests/CaptureTests.lua:53`: same live-value snapshot for the capture fixture.
- `Shared/Tests/FilterTests.lua`: all five filtering cases build a pure `FilterInput()` from `ClogsBridge.BuildDefaultSettings()` with `Enabled`, `LogTypes` and `MinLogType` initialized explicitly instead of reading live `GetSettings()`.
- `Client/Tests/FilterTests.lua:15`: pure settings input; the live client log level resolution is retained.
- `Server/Tests/RateLimitTests.lua:187-188`: the injected-limiter case snapshots live `PrintToConsole`/`StoreToFile` instead of asserting default values. This is the same class of remaining live assumption, reached only by a `clogs set` pre-state rather than by `clogs stop`.
- `Shared/Tests/FilterTests.lua`: new persistent nondefault-prestate regression "pure inputs ignore a seeded disabled live bridge" seeds live settings (`Enabled=false`, `LogTypes={Warning}`, `MinLogType=Warning`), asserts the pure-input filtering results are unchanged, and restores the captured live snapshot on every path.
- `Shared/Tests/FixtureTests.lua`: new persistent regression "preserves a seeded disabled live state on every fixture exit" seeds a nondefault live state, drives `WithLoggingSettings` through normal, assertion-failure and skip exits, asserts the seeded state survives each exit, and restores. The shared file runs in both realms.
- Author checks: pre-fix [004-R002-prefix-disabled.json](../../evidence/reviews/tasks/004-R002-prefix-disabled.json) / [004-R002-prefix-disabled.log](../../evidence/reviews/tasks/004-R002-prefix-disabled.log) reproduce 111 passes and 12 errors (server 73/6, client 38/6) under the `clogs stop` pre-state, matching the original roster. Post-fix, the same seeded state reports [004-R002-fixed-disabled.json](../../evidence/reviews/tasks/004-R002-fixed-disabled.json) / [004-R002-fixed-disabled.log](../../evidence/reviews/tasks/004-R002-fixed-disabled.log) with 129 passes, 0 errors, 0 skips and `outcome=complete` (server 83/0/0, client 46/0/0). Default state passes twice in the same generation: [004-suite-fixed-default.json](../../evidence/reviews/tasks/004-suite-fixed-default.json) / [004-suite-fixed-default.log](../../evidence/reviews/tasks/004-suite-fixed-default.log) and the immediate repeat [004-suite-fixed-repeat.json](../../evidence/reviews/tasks/004-suite-fixed-repeat.json). Preservation after the disabled-state suite is captured in [004-R002-preservation.log](../../evidence/reviews/tasks/004-R002-preservation.log): the client returns `R004_FINAL_PRESERVED_false` and the server still reports `Enabled=false`; `clogs start` then restored the operator state.

### Validation

- Managed authenticated lint on the corrected revision: [004-fixed-lint.json](../../evidence/reviews/tasks/004-fixed-lint.json) — no problems across 28 files. The intermediate capture with eight `redundant-parameter` warnings from the first boundary-test shape is retained as [004-fixed-lint-warnings.json](../../evidence/reviews/tasks/004-fixed-lint-warnings.json).
- Suites were executed after a source reload of the corrected revision; no further source changes were made between the final captures.
- Manual in-game verification is not required for these findings; both are covered by automated regressions and live client round trips.
- Limitation: the engine's own remote dispatch table is not observable from Lua, so the production path for extra-argument requests is demonstrated by the live client probes rather than by a unit test; the unit regressions exercise the same factory the registration uses. Log captures retain the connected test client's identity, as in the original review captures; copied JSON reports redact it.

## Resolution Verification

- **Verified At**: 2026-10-16
- **Implementation inspected**: `8103f65`, isolated branch `nat/resolutions-20261016/004-verify`.
- **Reviewer independence**: Fresh user-started review session; did not author these fixes.
- **Current review state**: Done; Issues Found: 2 (unchanged); Issues Left: 0.
- **Evidence exceptions**: None.

| Original report + finding ID | Verdict | Fix / current source | Verification evidence | Remaining work / accepted exception |
| --- | --- | --- | --- | --- |
| This report / R001 | Verified | Server/Index.lua binds dependencies in NewRemoteLogHandler; client adapter also excludes fixture parameters. Inspected actual registrations and persistent validation/limiter boundary regressions. | [Real remote probes](../../evidence/reviews/tasks/004-resolution-20261016-remote-boundary.json), [runtime](../../evidence/reviews/tasks/004-resolution-20261016-runtime.log.gz), [full suite](../../evidence/reviews/tasks/004-resolution-20261016-resolution004-e-20261016.json). Three extra table/scalar/mixed requests print RESOLUTION004_EXTRA_* through production with no callback exceptions; limiter regressions pass. | None. |
| This report / R002 | Verified | Pure filtering inputs and exact live snapshots replace default-state assumptions. Inspected fixture restoration after normal, assertion and skip exits. | [Disabled run E](../../evidence/reviews/tasks/004-resolution-20261016-resolution004-e-20261016.json), [immediate repeat F](../../evidence/reviews/tasks/004-resolution-20261016-resolution004-f-20261016.json), [server preservation](../../evidence/reviews/tasks/004-resolution-20261016-after-suite-server.json), [client preservation](../../evidence/reviews/tasks/004-resolution-20261016-after-suite-client.json). Both runs: Server 83/0/0, Client 46/0/0, complete; both realms remain Enabled=false afterwards. | None. |

### Task Acceptance and Closure

| Task / criterion | Current verdict | Evidence / exception decision | Needed verification |
| --- | --- | --- | --- |
| Task 013 / C01, C02, C03 | Verified | Disabled E/F captures above; persistent exact restoration, assertion and skip tests pass twice with one terminal reported client and no reload. | None. |
| Task 013 / C04, C05 | Verified | E/F immediate repeats; retained [focused orders](../../evidence/plans/013-focused-orders.log); native File cases pass; actual remote boundary probes preserve authority. | None. |
| Task 013 / C06 | Verified | Retained [baseline](../../evidence/plans/013-baseline-a-report.json), [R001 red](../../evidence/reviews/tasks/004-R001-boundary-red.log), [R002 red](../../evidence/reviews/tasks/004-R002-prefix-disabled.json), and current passing E/F reports. | None. |
| Task 013 / C07, C08 | Verified | [Independent lint](../../evidence/reviews/tasks/004-resolution-20261016-lint.json): 28 files clean; [inputs](../../evidence/reviews/tasks/004-resolution-20261016-inputs.json), [source closure](../../evidence/reviews/tasks/004-resolution-20261016-create.json), indexed exact captures. | None. |

### Execution Limits and Reconciled Records

Nanos World 1.160.1, isolated Linux offline server, one actual Windows light client, managed handle `6e977875cc5f41c585bd88785a6da5e8`. Initial 20-second client startup wait timed out, but that same owned client subsequently became ready and answered nonce-bound round trips; no duplicate launch. Run A is explicitly server-only (83 passes); B and C–F have terminal client reports (129 total passes each). No source changes or reload occurred between suites. Initial preservation snippets used a nonexistent Package.GetPackageExported API and then an unavailable package environment export; these diagnostic failures are retained, and corrected direct-global snippets independently return false on both realms after E/F. Operator state was restored with clogs start. Manager process-to-player attribution remains unavailable; these results prove observed connected-client behavior, not process attribution.

Original reviews 001–003 are Done and do not block task 013. Review 004, task 013 and its explicitly linked plan are reconciled to Done; historical assessments above remain unchanged.
