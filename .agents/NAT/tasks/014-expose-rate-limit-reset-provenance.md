# Task: Expose Rate Limit Reset Provenance

- **Created At**: 2026-10-16T19:25:14+00:00

- **Status**: Planned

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

- [ ] A bounded burst after setting a limit produces a drop summary with the active limit; reload exposes the effective reset value.
- [ ] Reapplying the override after reload reproduces the control; teardown restores defaults and status confirms them.
- [ ] Existing rate-limit, settings sync and feedback-loop tests remain green.
- [ ] For behavior changes, add meaningful Collider regression tests first and retain the observed baseline and passing results. If the current revision already passes, record that result rather than manufacturing RED.
- [ ] Store retained captures under `.agents/NAT/evidence/plans/` when cited by a plan Execution Report, otherwise `evidence/tasks/`; copy Collider reports there before citation, index every artifact, and cite exact filenames. Record actual engine/dependency revisions and unavailable native coverage explicitly.
- [ ] Run configured managed lint for changed Lua and the relevant focused/full suites; documentation-only changes verify examples and links. Preserve package rules and report pre-existing diagnostics separately.

## Guidance

### File Locations

- `Server/`
- `Shared/`
- `README.md`
- `Server/Tests/`

Confirm exact file locations against the current tree before implementation. Use the owning package's isolated source and pinned runtime closure. Keep unrelated consumers and world resources intact. This ticket records follow-up work; it does not certify acceptance or change earlier task/review statuses.

## Questions for the Implementer

None.
